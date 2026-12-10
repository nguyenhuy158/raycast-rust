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
const UNIT_SYMBOLS: &str = "°µμ/²³ ";
const CONVERSION_BUDGET: std::time::Duration = std::time::Duration::from_millis(12);

struct ConversionDeadline(std::time::Instant);

impl fend_core::Interrupt for ConversionDeadline {
    fn should_interrupt(&self) -> bool {
        self.0.elapsed() >= CONVERSION_BUDGET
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
        .max()?;
    let quantity = query[..split.0].trim();
    let destination = query[split.0 + split.1..].trim();
    let unit_start = quantity.find(|c: char| !(c.is_ascii_digit() || "+-.".contains(c)))?;
    let number = &quantity[..unit_start];
    let source = quantity[unit_start..].trim();
    let valid_unit = |unit: &str| {
        unit.contains(char::is_alphabetic)
            && unit
                .chars()
                .all(|c| c.is_alphabetic() || UNIT_SYMBOLS.contains(c))
    };
    if !valid_unit(source) || !valid_unit(destination) || !number.parse::<f64>().ok()?.is_finite() {
        return None;
    }
    let expression = format!(
        "{number} {} to {}",
        engine_unit(source),
        engine_unit(destination)
    );
    let result = fend_core::evaluate_with_interrupt(
        &expression,
        &mut fend_core::Context::new(),
        &ConversionDeadline(std::time::Instant::now()),
    )
    .ok()?;
    Some(UnitConversion {
        answer: result.get_main_result().into(),
        source: source.into(),
        destination: destination.into(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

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
