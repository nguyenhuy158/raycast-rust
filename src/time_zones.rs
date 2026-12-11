use chrono::{DateTime, Datelike, NaiveDate, NaiveTime, Offset, TimeDelta, TimeZone, Utc};
use chrono_tz::{Tz, TZ_VARIANTS};
use std::collections::HashMap;
use std::sync::OnceLock;

const MAX_QUERY_BYTES: usize = 256;
const CLOCK_DIGITS: usize = 2;
const SUPPORTED_YEARS: std::ops::RangeInclusive<i32> = 1..=9999;
const AM: &str = "am";
const PM: &str = "pm";
const PLUS: &str = " + ";
const TIME_IN: &str = "time in ";
const TIME_DIFF: &str = "time diff ";
const DIFF: &str = "diff ";
const IN: &str = " in ";
const TO: &str = " to ";
const DATE_FORMAT: &str = "%Y-%m-%d";
const CLOCK_FORMAT: &str = "%H:%M";
const NOON: u32 = 12;
const SECONDS_PER_HOUR: i32 = 3600;
const SECONDS_PER_MINUTE: i32 = 60;
const MINUTES_PER_HOUR: i32 = 60;
const ALIASES: &[(&str, Tz)] = &[
    ("utc", Tz::UTC),
    ("gmt", Tz::UTC),
    ("ldn", Tz::Europe__London),
    ("sf", Tz::America__Los_Angeles),
    ("san francisco", Tz::America__Los_Angeles),
    ("nyc", Tz::America__New_York),
    ("jfk", Tz::America__New_York),
    ("sfo", Tz::America__Los_Angeles),
    ("lhr", Tz::Europe__London),
    ("são paulo", Tz::America__Sao_Paulo),
    ("hanoi", Tz::Asia__Ho_Chi_Minh),
    ("hcm", Tz::Asia__Ho_Chi_Minh),
    ("saigon", Tz::Asia__Ho_Chi_Minh),
    ("ho chi minh city", Tz::Asia__Ho_Chi_Minh),
];

#[derive(uniffi::Record)]
pub struct ClockAnswer {
    pub answer: String,
    pub instant: i64,
    pub source_offset: i32,
    pub destination_offset: i32,
    pub day_difference: i32,
}

fn resolve_zone(name: &str) -> Option<Tz> {
    static ZONES: OnceLock<HashMap<String, Option<Tz>>> = OnceLock::new();
    let zones = ZONES.get_or_init(|| {
        let mut names = HashMap::new();
        for zone in TZ_VARIANTS {
            let name = zone.name().to_ascii_lowercase();
            if let Some((_, city)) = name.rsplit_once('/') {
                let city = city.replace('_', " ");
                names
                    .entry(city)
                    .and_modify(|value| *value = None)
                    .or_insert(Some(zone));
            }
            names.insert(name, Some(zone));
        }
        for &(name, zone) in ALIASES {
            names.insert(name.to_string(), Some(zone));
        }
        names
    });
    zones.get(name).copied().flatten()
}

fn read_clock(input: &str) -> Option<NaiveTime> {
    let (digits, meridiem) = if let Some(digits) = input.strip_suffix(AM) {
        (digits, Some(false))
    } else if let Some(digits) = input.strip_suffix(PM) {
        (digits, Some(true))
    } else {
        (input, None)
    };
    let (hours, minutes) = digits.split_once(':').unwrap_or((digits, "00"));
    if hours.is_empty()
        || hours.len() > CLOCK_DIGITS
        || minutes.len() != CLOCK_DIGITS
        || !hours
            .bytes()
            .chain(minutes.bytes())
            .all(|b| b.is_ascii_digit())
    {
        return None;
    }
    let mut hour = hours.parse().ok()?;
    if let Some(pm) = meridiem {
        if !(1..=NOON).contains(&hour) {
            return None;
        }
        hour = hour % NOON + if pm { NOON } else { 0 };
    }
    NaiveTime::from_hms_opt(hour, minutes.parse().ok()?, 0)
}

fn duration(input: &str) -> Option<TimeDelta> {
    let (amount, unit) = input.split_once(' ')?;
    let amount = amount.parse().ok()?;
    match unit {
        "minute" | "minutes" => TimeDelta::try_minutes(amount),
        "hour" | "hours" => TimeDelta::try_hours(amount),
        _ => None,
    }
}

fn clock_at(instant: DateTime<Utc>, source: Tz, destination: Tz) -> ClockAnswer {
    let from = instant.with_timezone(&source);
    let to = instant.with_timezone(&destination);
    ClockAnswer {
        answer: to.format(CLOCK_FORMAT).to_string(),
        instant: instant.timestamp(),
        source_offset: from.offset().fix().local_minus_utc(),
        destination_offset: to.offset().fix().local_minus_utc(),
        day_difference: (to.date_naive() - from.date_naive()).num_days() as i32,
    }
}

fn shifted(now: DateTime<Utc>, delay: TimeDelta) -> Option<DateTime<Utc>> {
    let result = now.checked_add_signed(delay)?;
    SUPPORTED_YEARS.contains(&result.year()).then_some(result)
}

fn current_time(rest: &str, now: DateTime<Utc>, local: Tz) -> Option<ClockAnswer> {
    if let Some((city, offset)) = rest.split_once(PLUS) {
        let zone = resolve_zone(city)?;
        return Some(clock_at(shifted(now, duration(offset)?)?, zone, zone));
    }
    if let Some((offset, city)) = rest.split_once(IN) {
        return Some(clock_at(
            shifted(now, duration(offset)?)?,
            local,
            resolve_zone(city)?,
        ));
    }
    if let Some(delay) = duration(rest) {
        return Some(clock_at(shifted(now, delay)?, local, local));
    }
    Some(clock_at(now, local, resolve_zone(rest)?))
}

#[uniffi::export]
pub fn calculate_time_zone(
    input: String,
    now_seconds: i64,
    local_zone: String,
) -> Option<ClockAnswer> {
    let raw = input.trim();
    if raw.is_empty() || raw.len() > MAX_QUERY_BYTES {
        return None;
    }
    let first = raw.as_bytes()[0].to_ascii_lowercase();
    if !first.is_ascii_digit() && first != b't' && first != b'd' {
        return None;
    }
    let query = raw
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .to_lowercase();
    let now = DateTime::from_timestamp(now_seconds, 0)?;
    if !SUPPORTED_YEARS.contains(&now.year()) {
        return None;
    }
    let local = || resolve_zone(&local_zone.to_ascii_lowercase());
    if let Some(rest) = query.strip_prefix(TIME_IN) {
        return current_time(rest, now, local()?);
    }
    if let Some(city) = query
        .strip_prefix(TIME_DIFF)
        .or_else(|| query.strip_prefix(DIFF))
    {
        let mut result = clock_at(now, local()?, resolve_zone(city)?);
        let delta = result.destination_offset - result.source_offset;
        let sign = if delta < 0 { "-" } else { "+" };
        let hours = delta.abs() / SECONDS_PER_HOUR;
        let minutes = delta.abs() / SECONDS_PER_MINUTE % MINUTES_PER_HOUR;
        result.answer = if minutes == 0 {
            format!("{sign}{hours} h")
        } else {
            format!("{sign}{hours} h {minutes} min")
        };
        return Some(result);
    }
    let (from, to) = query.rsplit_once(IN).or_else(|| query.rsplit_once(TO))?;
    let mut words = from.split_whitespace();
    let mut first = words.next()?;
    let date = if first.contains('-') {
        let date = NaiveDate::parse_from_str(first, DATE_FORMAT).ok()?;
        if !SUPPORTED_YEARS.contains(&date.year()) {
            return None;
        }
        first = words.next()?;
        Some(date)
    } else {
        None
    };
    let mut words = words.peekable();
    let token = if matches!(words.peek(), Some(&AM | &PM)) {
        format!("{first}{}", words.next()?)
    } else {
        first.to_string()
    };
    let time = read_clock(&token)?;
    let city = words.collect::<Vec<_>>().join(" ");
    let source = if city.is_empty() {
        local()?
    } else {
        resolve_zone(&city)?
    };
    let destination = resolve_zone(to)?;
    let date = date.unwrap_or_else(|| now.with_timezone(&source).date_naive());
    let instant = source
        .from_local_datetime(&date.and_time(time))
        .single()?
        .to_utc();
    Some(clock_at(instant, source, destination))
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: i64 = 1_767_262_200;

    fn convert(query: &str) -> Option<ClockAnswer> {
        calculate_time_zone(query.to_owned(), NOW, "Asia/Ho_Chi_Minh".to_owned())
    }

    #[test]
    fn resolves_cities_and_case_insensitive_iana_names_offline() {
        assert_eq!(convert("5pm ldn in sf").unwrap().answer, "09:00");
        assert_eq!(
            convert("2026-03-15 5 PM London in San Francisco")
                .unwrap()
                .answer,
            "10:00"
        );
        assert_eq!(
            convert("2026-03-30 17:00 europe/london to America/Los_Angeles")
                .unwrap()
                .answer,
            "09:00"
        );
        assert_eq!(
            convert("time in Tokyo").unwrap().destination_offset,
            9 * 3600
        );
        assert_eq!(
            convert("time in São Paulo").unwrap().destination_offset,
            -3 * 3600
        );
        assert_eq!(
            convert("time in JFK").unwrap().destination_offset,
            -5 * 3600
        );
        assert_eq!(convert("diff Kathmandu").unwrap().answer, "-1 h 15 min");
        assert_eq!(convert("time diff Paris").unwrap().answer, "-6 h");
        let next = convert("2026-01-01 11:30pm New York in Tokyo").unwrap();
        assert_eq!((next.answer.as_str(), next.day_difference), ("13:30", 1));
        let previous = convert("12 am Tokyo in Los Angeles").unwrap();
        assert_eq!(
            (previous.answer.as_str(), previous.day_difference),
            ("07:00", -1)
        );
    }

    #[test]
    fn uses_source_calendar_date_and_elapsed_time_across_dst() {
        let now = DateTime::parse_from_rfc3339("2026-03-08T06:30:00Z")
            .unwrap()
            .timestamp();
        let at = |q: &str| calculate_time_zone(q.into(), now, "Pacific/Honolulu".into()).unwrap();
        assert_eq!(at("time in new york + 1 hour").answer, "03:30");
        assert_eq!(at("time in 1 hour in New York").answer, "03:30");
        assert_eq!(at("time in 90 minutes").answer, "22:00");
        assert_eq!(
            at("12 am tokyo in UTC").instant,
            DateTime::parse_from_rfc3339("2026-03-07T15:00:00Z")
                .unwrap()
                .timestamp()
        );
        assert_eq!(at("5pm in sf").answer, "19:00");
    }

    #[test]
    fn rejects_gaps_folds_and_unrecognized_input() {
        for query in [
            "2026-03-08 02:30 New York in UTC",
            "2026-11-01 1:30am New York in UTC",
            "2026-02-30 5pm ldn in sf",
            "24:01 ldn in sf",
            "0pm ldn in sf",
            "9:7am ldn in sf",
            "time in Atlantis",
            "application search",
            "15 usd to jpy",
            "5 N in kg*m/s^2",
            "time in 9999999999999999 hours",
        ] {
            assert!(convert(query).is_none(), "{query}");
        }
    }
}
