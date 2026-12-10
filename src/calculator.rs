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

#[cfg(test)]
mod tests {
    use super::*;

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
