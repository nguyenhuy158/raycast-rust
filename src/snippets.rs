#[uniffi::export]
pub fn match_snippet_keyword(suffix: String, keywords: Vec<String>) -> Option<String> {
    keywords
        .into_iter()
        .filter(|keyword| {
            !keyword.is_empty()
                && suffix.strip_suffix(keyword.as_str()).is_some_and(|prefix| {
                    prefix
                        .chars()
                        .next_back()
                        .is_none_or(|c| !c.is_alphanumeric() && c != '_')
                })
        })
        .max_by_key(|keyword| keyword.len())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chooses_longest_keyword_at_a_boundary() {
        for (text, expected) in [
            ("td", Some("td")),
            ("📝 !td", Some("!td")),
            ("wordtd", None),
            ("_td", None),
            ("tdx", None),
        ] {
            let keywords = ["", "td", "!td"].map(String::from).into();
            assert_eq!(
                match_snippet_keyword(text.into(), keywords).as_deref(),
                expected
            );
        }
    }
}
