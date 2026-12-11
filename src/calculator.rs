use std::time::{Duration, Instant};

const MAX_EXPRESSION: usize = 256;
const CURRENCY_CODE_LEN: usize = 3;
const CALCULATION_OPERATORS: &str = "+-*/%^()";
const RESULT_PRECISION: usize = 12;

#[derive(uniffi::Record)]
pub struct CurrencyQuery {
    pub amount: f64,
    pub source: String,
    pub destination: String,
}

#[uniffi::export]
pub fn parse_currency(input: String) -> Option<CurrencyQuery> {
    let mut words = input.split_whitespace();
    let amount = words.next()?.parse::<f64>().ok()?;
    let source = words.next()?.to_ascii_uppercase();
    if !words.next()?.eq_ignore_ascii_case("to") {
        return None;
    }
    let destination = words.next()?.to_ascii_uppercase();
    let valid_code =
        |s: &str| s.len() == CURRENCY_CODE_LEN && s.bytes().all(|b| b.is_ascii_uppercase());
    (words.next().is_none()
        && amount.is_finite()
        && valid_code(&source)
        && valid_code(&destination))
    .then_some(CurrencyQuery {
        amount,
        source,
        destination,
    })
}

const PERCENT_SCALE: f64 = 100.0;
const CURRENCY_SYMBOLS: [char; 5] = ['$', '€', '£', '¥', '₹'];

#[derive(uniffi::Record)]
pub struct PercentageAnswer {
    pub answer: String,
    pub operation: String,
}

#[uniffi::export]
pub fn calculate_percentage(input: String) -> Option<PercentageAnswer> {
    if input.len() > MAX_EXPRESSION || !input.contains('%') {
        return None;
    }
    let lower = input.to_ascii_lowercase();
    let (rate, words) = lower.trim().split_once('%')?;
    let rate = rate.trim().parse::<f64>().ok()? / PERCENT_SCALE;
    if !rate.is_finite() {
        return None;
    }
    let words: Vec<_> = words.split_whitespace().collect();
    let (words, people) = match words.as_slice() {
        [prefix @ .., "split", count] => {
            (prefix, count.parse::<std::num::NonZeroU32>().ok()?.get())
        }
        other => (other, 1),
    };
    let (label, factor, amount) = match words {
        ["of", amount] => ("Percentage", rate, *amount),
        ["off", amount] => ("Discount", 1.0 - rate, *amount),
        ["tip", "on", amount] => ("Total with tip", 1.0 + rate, *amount),
        ["vat", "in", amount] => ("Included VAT", rate / (1.0 + rate), *amount),
        ["decrease", "from", amount] => ("Decrease", 1.0 - rate, *amount),
        ["increase", "from", amount] => ("Increase", 1.0 + rate, *amount),
        _ => return None,
    };
    let symbol = amount
        .chars()
        .next()
        .filter(|c| CURRENCY_SYMBOLS.contains(c));
    let value = symbol
        .and_then(|c| amount.strip_prefix(c))
        .unwrap_or(amount);
    let total = value.parse::<f64>().ok()? * factor / f64::from(people);
    if !total.is_finite() {
        return None;
    }
    let answer = match symbol {
        Some(symbol) => {
            let sign = if total.is_sign_negative() { "-" } else { "" };
            let value = total.abs();
            if symbol == '¥' {
                format!("{sign}{symbol}{value:.0}")
            } else {
                format!("{sign}{symbol}{value:.2}")
            }
        }
        None => compact_number(total)?,
    };
    let operation = if people > 1 {
        format!("{label} per person")
    } else {
        label.to_owned()
    };
    Some(PercentageAnswer { answer, operation })
}

#[uniffi::export]
pub fn calculate(input: String) -> Option<String> {
    let expression = input.trim();
    if expression.len() > MAX_EXPRESSION
        || !expression.contains(|c: char| c.is_ascii_digit())
        || !expression.contains(|c: char| CALCULATION_OPERATORS.contains(c))
    {
        return None;
    }
    let result = meval::eval_str(expression).ok()?;
    compact_number(result)
}

fn compact_number(result: f64) -> Option<String> {
    if !result.is_finite() {
        return None;
    }
    if result.fract() == 0.0 {
        return Some(result.to_string());
    }
    let compact = format!("{result:.RESULT_PRECISION$e}");
    let rounded = compact.parse::<f64>().ok()?;
    Some(rounded.to_string())
}

const CONVERSION_KEYWORDS: [&str; 2] = [" to ", " in "];
const UNIT_SYMBOLS: &str = "°µμ²³ ";
const CONVERSION_CPU_BUDGET: Duration = Duration::from_millis(12);
const CONVERSION_WALL_LIMIT: Duration = Duration::from_millis(100);

struct ConversionDeadline {
    wall_start: Instant,
    cpu_start: Option<Duration>,
}

impl ConversionDeadline {
    fn start() -> Self {
        Self {
            wall_start: Instant::now(),
            cpu_start: Self::thread_cpu_time(),
        }
    }

    fn thread_cpu_time() -> Option<Duration> {
        cpu_time::ThreadTime::try_now()
            .ok()
            .map(|time| time.as_duration())
    }
}

impl fend_core::Interrupt for ConversionDeadline {
    fn should_interrupt(&self) -> bool {
        let wall = self.wall_start.elapsed();
        if wall < CONVERSION_CPU_BUDGET {
            return false;
        }
        wall >= CONVERSION_WALL_LIMIT
            || self
                .cpu_start
                .and_then(|start| Self::thread_cpu_time()?.checked_sub(start))
                .is_none_or(|cpu| cpu >= CONVERSION_CPU_BUDGET)
    }
}

#[derive(uniffi::Record)]
pub struct UnitConversion {
    pub answer: String,
    pub source: String,
    pub destination: String,
}

fn engine_unit(unit: &str) -> &str {
    match unit {
        "in" => "inch",
        "c" | "°c" => "°C",
        "f" | "°f" => "°F",
        _ => unit,
    }
}

const UNIT_OPERATORS: [char; 3] = ['*', '·', '/'];
const HEIGHT_FEET: [char; 2] = ['′', '\''];
const HEIGHT_INCHES: [char; 2] = ['″', '"'];

fn decimal_prefix(input: &str) -> Option<(&str, &str)> {
    let end = input
        .find(|c: char| !(c.is_ascii_digit() || "+-.".contains(c)))
        .unwrap_or(input.len());
    let (number, rest) = input.split_at(end);
    number
        .parse::<f64>()
        .ok()?
        .is_finite()
        .then_some((number, rest.trim()))
}

fn unit_factor(input: &str) -> bool {
    let (name, exponent) = input
        .trim()
        .split_once('^')
        .map_or((input.trim(), None), |(name, exponent)| {
            (name, Some(exponent))
        });
    name.contains(char::is_alphabetic)
        && name
            .chars()
            .all(|c| c.is_alphabetic() || UNIT_SYMBOLS.contains(c))
        && exponent.is_none_or(|power| power.parse::<i8>().is_ok())
}

fn valid_unit(input: &str) -> bool {
    input.split(UNIT_OPERATORS).all(unit_factor)
}

fn height(input: &str) -> Option<String> {
    let (feet, rest) = input.split_once(HEIGHT_FEET)?;
    let inches = rest.trim().strip_suffix(HEIGHT_INCHES)?.trim();
    let feet: u32 = feet.trim().parse().ok()?;
    let (inches, tail) = decimal_prefix(inches)?;
    (tail.is_empty() && !inches.starts_with('-')).then(|| format!("({feet} feet + {inches} inch)"))
}

fn conversion(expression: String, source: &str, destination: &str) -> Option<UnitConversion> {
    let result = fend_core::evaluate_with_interrupt(
        &expression.replace('·', "*"),
        &mut fend_core::Context::new(),
        &ConversionDeadline::start(),
    )
    .ok()?;
    Some(UnitConversion {
        answer: result.get_main_result().into(),
        source: source.into(),
        destination: destination.into(),
    })
}

fn quantity(input: &str) -> Option<(String, &str)> {
    let (number, unit) = decimal_prefix(input.trim())?;
    valid_unit(unit).then(|| (format!("{number} {}", engine_unit(unit)), unit))
}

#[uniffi::export]
pub fn convert_units(input: String) -> Option<UnitConversion> {
    let query = input.trim();
    if query.len() > MAX_EXPRESSION
        || !query.starts_with(|c: char| c.is_ascii_digit() || "+-.".contains(c))
    {
        return None;
    }
    let normalized = query.to_ascii_lowercase();
    let split = CONVERSION_KEYWORDS
        .iter()
        .filter_map(|keyword| {
            normalized
                .rfind(keyword)
                .map(|offset| (offset, keyword.len()))
        })
        .max();
    if let Some((offset, length)) = split {
        let raw = query[..offset].trim();
        let destination = query[offset + length..].trim();
        if !valid_unit(destination) {
            return None;
        }
        let (value, source) = if let Some(value) = height(raw) {
            (value, "Feet and Inches")
        } else {
            quantity(raw)?
        };
        return conversion(
            format!("{value} to {}", engine_unit(destination)),
            source,
            destination,
        );
    }
    let (left, right) = query.split_once(['*', '·'])?;
    let (left, _) = quantity(left)?;
    let (right, _) = quantity(right)?;
    conversion(format!("({left}) * ({right})"), "Product", "Compound unit")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn suspended_conversion_keeps_its_cpu_budget_and_respects_wall_limit() {
        use fend_core::Interrupt;

        let mut deadline = ConversionDeadline::start();
        deadline.wall_start -= CONVERSION_CPU_BUDGET;
        let result = fend_core::evaluate_with_interrupt(
            "5 N to kg*m/s^2",
            &mut fend_core::Context::new(),
            &deadline,
        )
        .unwrap();
        assert_eq!(result.get_main_result(), "5 kg m / s^2");
        deadline.cpu_start = None;
        assert!(deadline.should_interrupt());
        let mut expired = ConversionDeadline::start();
        expired.wall_start -= CONVERSION_WALL_LIMIT;
        assert!(expired.should_interrupt());
    }

    #[test]
    fn active_conversion_exhausts_its_cpu_budget() {
        use fend_core::Interrupt;

        let deadline = ConversionDeadline::start();
        let cpu_start = deadline.cpu_start.unwrap();
        while ConversionDeadline::thread_cpu_time().unwrap() - cpu_start < CONVERSION_CPU_BUDGET {
            std::hint::spin_loop();
        }
        assert!(deadline.should_interrupt());
    }

    #[test]
    fn physical_and_affine_unit_conversions() {
        for (query, answer) in [
            ("10ft in m", "3.048 m"),
            ("1 chain in yards", "22 yards"),
            ("32°F to °C", "0 °C"),
            ("-40 °C in °F", "-40 °F"),
            ("1.25 kg to g", "1250 g"),
            ("1 in in cm", "2.54 cm"),
            ("90 km/h to m/s", "25 m / s"),
            ("491.67 rankine in celsius", "0 celsius"),
        ] {
            assert_eq!(
                convert_units(query.into()).map(|c| c.answer),
                Some(answer.into()),
                "{query}"
            );
        }
        for query in [
            "1 m to kg",
            "Finder",
            "1 USD to JPY",
            "1 kg to",
            "1; 5 kg in g",
            "1/0",
        ] {
            assert!(convert_units(query.into()).is_none(), "{query}");
        }
    }

    #[test]
    fn compound_units_and_heights() {
        for (query, answer) in [
            ("5 N in kg*m/s^2", "5 kg m / s^2"),
            ("3 kg * 2 m", "6 kg m"),
            ("6′2″ to m", "1.8796 m"),
            ("6'2\" to cm", "187.96 cm"),
        ] {
            assert_eq!(
                convert_units(query.into()).map(|c| c.answer),
                Some(answer.into()),
                "{query}"
            );
        }
        for query in [
            "1 kg in m^2",
            "5 N in kg**m/s^2",
            "6′two″ to m",
            "3 kg *",
            "3 kg * 2",
            "6′-2″ to m",
        ] {
            assert!(convert_units(query.into()).is_none(), "{query}");
        }
    }

    #[test]
    fn money_and_percentages() {
        for (query, answer) in [
            ("20% off 80", "64"),
            ("15% tip on $80", "$92.00"),
            ("20% vat in 120", "20"),
            ("25% off $60 split 3", "$15.00"),
            ("15% decrease from 813", "691.05"),
            ("10% OF 12", "1.2"),
            ("10% increase from £20", "£22.00"),
        ] {
            assert_eq!(calculate_percentage(query.into()).unwrap().answer, answer);
        }
        for query in [
            "10% tip $80",
            "10% of 20 split 0",
            "1% of $$10",
            "-100% vat in 12",
            "20% of NaN",
            "5%2",
        ] {
            assert!(calculate_percentage(query.into()).is_none());
        }
        assert_eq!(calculate("5%2".into()).unwrap(), "1");
    }

    #[test]
    fn arithmetic_and_currency_queries() {
        for (input, expected) in [
            ("24*7", "168"),
            ("(1+2)^3", "27"),
            ("0.1+0.2", "0.3"),
            ("1/100000000000000", "0.00000000000001"),
        ] {
            assert_eq!(calculate(input.into()).as_deref(), Some(expected));
        }
        for input in ["Safari", "1/0", "24*", "100 USD to JPY"] {
            assert!(calculate(input.into()).is_none());
        }
        let q = parse_currency("100 UsD TO jpy".into()).unwrap();
        assert_eq!(
            (q.amount, q.source.as_str(), q.destination.as_str()),
            (100., "USD", "JPY")
        );
        for input in ["NaN USD to JPY", "100 USD to J", "100 USD to JPY extra"] {
            assert!(parse_currency(input.into()).is_none());
        }
    }
}
