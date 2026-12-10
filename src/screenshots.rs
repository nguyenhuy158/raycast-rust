#[derive(Default, uniffi::Record)]
pub struct ScreenshotFilter {
    pub term: String,
    pub name: String,
    pub text: String,
    pub date: String,
}

#[uniffi::export]
pub fn screenshot_filter(query: String) -> ScreenshotFilter {
    let mut filter = ScreenshotFilter::default();
    enum Field {
        Term,
        Name,
        Text,
        Date,
    }
    let mut field = Field::Term;
    for word in query.split_whitespace() {
        let mut value = word;
        if let Some((prefix, rest)) = word.split_once(':') {
            let next = match prefix.to_ascii_lowercase().as_str() {
                "name" => Some(Field::Name),
                "text" => Some(Field::Text),
                "date" => Some(Field::Date),
                _ => None,
            };
            if let Some(next) = next {
                field = next;
                value = rest;
            }
        }
        let target = match field {
            Field::Term => &mut filter.term,
            Field::Name => &mut filter.name,
            Field::Text => &mut filter.text,
            Field::Date => &mut filter.date,
        };
        if !value.is_empty() {
            if !target.is_empty() {
                target.push(' ');
            }
            target.push_str(value);
        }
    }
    filter
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_phrases_and_combines_filters() {
        let query =
            screenshot_filter("work Name:release notes date:last week text:invoice number".into());
        assert_eq!(
            (
                query.term.as_str(),
                query.name.as_str(),
                query.text.as_str(),
                query.date.as_str()
            ),
            ("work", "release notes", "invoice number", "last week")
        );
    }
}
