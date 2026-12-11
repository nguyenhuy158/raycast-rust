use chrono::{DateTime, Datelike, Duration, FixedOffset, Month, NaiveDate, Weekday};

const UNTIL: &str = "days until ";
const SINCE: &str = "days since ";
const MONTH_LEFT: &str = "days left in this month";
const WORKDAYS_LEFT: &str = "workdays left in this month";
const DATE_FORMAT: &str = "%Y-%m-%d";
const MAX_QUERY_BYTES: usize = 128;
const GREGORIAN_LEAP_GAP: i32 = 8;
const LAST_POSSIBLE_DAY: u32 = 31;
const YEARS: std::ops::RangeInclusive<i32> = 1..=9999;

#[derive(uniffi::Record)]
pub struct CalendarDayAnswer {
    pub count: i64,
    pub target: String,
    pub weekdays: bool,
}

fn named_date(input: &str, today: NaiveDate, direction: i32) -> Option<NaiveDate> {
    if let Ok(date) = NaiveDate::parse_from_str(input, DATE_FORMAT) {
        return YEARS.contains(&date.year()).then_some(date);
    }
    let mut words = input.split_whitespace();
    let first = words.next()?;
    let second = words.next();
    let (month, day) = match first.parse::<Month>() {
        Ok(month) => (month, second.map_or(Some(1), |s| s.parse().ok())?),
        Err(_) => (second?.parse::<Month>().ok()?, first.parse().ok()?),
    };
    let explicit_year = words.next();
    if words.next().is_some() {
        return None;
    }
    let month = month.number_from_month();
    if let Some(year) = explicit_year {
        let year = year.parse().ok()?;
        return YEARS
            .contains(&year)
            .then(|| NaiveDate::from_ymd_opt(year, month, day))?;
    }
    (0..=GREGORIAN_LEAP_GAP)
        .map(|offset| today.year() + direction * offset)
        .filter(|year| YEARS.contains(year))
        .filter_map(|year| NaiveDate::from_ymd_opt(year, month, day))
        .find(|date| {
            if direction > 0 {
                *date >= today
            } else {
                *date <= today
            }
        })
}

#[uniffi::export]
pub fn calculate_calendar_days(
    input: String,
    now_seconds: i64,
    local_offset: i32,
) -> Option<CalendarDayAnswer> {
    let raw = input.trim();
    if raw.len() > MAX_QUERY_BYTES
        || !matches!(raw.as_bytes().first()?.to_ascii_lowercase(), b'd' | b'w')
    {
        return None;
    }
    let query = raw
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .to_ascii_lowercase();
    let today = DateTime::from_timestamp(now_seconds, 0)?
        .with_timezone(&FixedOffset::east_opt(local_offset)?)
        .date_naive();
    if !YEARS.contains(&today.year()) {
        return None;
    }
    let weekdays = query == WORKDAYS_LEFT;
    let (target, direction) = if query == MONTH_LEFT || weekdays {
        (
            (today.day()..=LAST_POSSIBLE_DAY)
                .rev()
                .find_map(|day| today.with_day(day))?,
            1,
        )
    } else if let Some(date) = query.strip_prefix(UNTIL) {
        (named_date(date, today, 1)?, 1)
    } else {
        (named_date(query.strip_prefix(SINCE)?, today, -1)?, -1)
    };
    let days = (target - today).num_days();
    let count = if weekdays {
        (1..=days)
            .filter(|day| {
                !matches!(
                    (today + Duration::days(*day)).weekday(),
                    Weekday::Sat | Weekday::Sun
                )
            })
            .count() as i64
    } else {
        days * i64::from(direction)
    };
    Some(CalendarDayAnswer {
        count,
        target: target.format(DATE_FORMAT).to_string(),
        weekdays,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn count(query: &str, instant: &str, offset: i32) -> Option<(i64, String)> {
        let now = DateTime::parse_from_rfc3339(instant).unwrap().timestamp();
        calculate_calendar_days(query.into(), now, offset)
            .map(|answer| (answer.count, answer.target))
    }

    #[test]
    fn counts_civil_days_across_short_days_and_local_midnight() {
        let march = "2026-03-08T07:30:00Z";
        assert_eq!(
            count("days until 31 Mar", march, -8 * 3600),
            Some((24, "2026-03-31".into()))
        );
        assert_eq!(
            count("days until 31 Mar", march, -5 * 3600),
            Some((23, "2026-03-31".into()))
        );
        assert_eq!(count("days since march", march, 0).unwrap().0, 7);
        assert_eq!(
            count(" DAYS  UNTIL December ", march, 0).unwrap().1,
            "2026-12-01"
        );
        assert_eq!(count("days since Dec 31 2026", march, 0).unwrap().0, -298);
        assert_eq!(count("days until 2026-03-08", march, 0).unwrap().0, 0);
    }

    #[test]
    fn finds_leap_days_and_excludes_today_from_remaining_weekdays() {
        let friday = "2024-02-23T19:00:00Z";
        assert_eq!(
            count("workdays left in this month", friday, 0).unwrap().0,
            4
        );
        assert_eq!(count("days left in this month", friday, 0).unwrap().0, 6);
        assert_eq!(
            count("workdays left in this month", "2024-02-29T23:00:00Z", 0)
                .unwrap()
                .0,
            0
        );
        assert_eq!(
            count("days until February 29", "2096-03-01T00:00:00Z", 0)
                .unwrap()
                .1,
            "2104-02-29"
        );
        assert_eq!(
            count("days since 29 Feb", "2104-02-28T00:00:00Z", 0)
                .unwrap()
                .1,
            "2096-02-29"
        );
        for invalid in [
            "days until 31 Apr",
            "days since march 99",
            "days until 2025-02-29",
            "days until 2 May 2020 extra",
            "Documents",
        ] {
            assert!(count(invalid, friday, 0).is_none());
        }
    }
}
