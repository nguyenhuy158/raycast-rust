mod calculator;
mod clipboard_import;
pub use clipboard_import::{RaycastClipBatch, RaycastClipItem, RaycastClipRow, RaycastExportError};
mod catalog;
mod file_search;
mod focus;
mod meeting;
mod quick_ai;
mod snippets;
mod windows;

use std::sync::Arc;

uniffi::setup_scaffolding!();

#[uniffi::export]
pub fn search_actions(titles: Vec<String>, query: String) -> Vec<u64> {
    let keys: Vec<_> = titles.iter().map(|title| title.to_lowercase()).collect();
    catalog::search_keys(keys.iter().map(String::as_str), &query)
        .into_iter()
        .map(|index| index as u64)
        .collect()
}

#[derive(uniffi::Object)]
pub struct Catalog {
    apps: Vec<catalog::App>,
}

#[derive(uniffi::Record)]
pub struct Application {
    pub name: String,
    pub path: String,
}

#[uniffi::export]
impl Catalog {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(Self {
            apps: catalog::installed(),
        })
    }

    pub fn search(&self, query: String) -> Vec<u64> {
        catalog::search(&self.apps, &query)
            .into_iter()
            .map(|index| index as u64)
            .collect()
    }

    pub fn application(&self, index: u64) -> Option<Application> {
        let app = self.apps.get(usize::try_from(index).ok()?)?;
        Some(Application {
            name: app.name.clone(),
            path: app.path.to_str()?.to_owned(),
        })
    }
}

#[derive(uniffi::Record)]
pub struct SearchLink {
    pub name: String,
    pub template: String,
}

#[uniffi::export]
pub fn search_links() -> Vec<SearchLink> {
    [
        (
            "YouTube",
            "https://www.youtube.com/results?search_query={query}",
        ),
        ("Google", "https://www.google.com/search?q={query}"),
        (
            "Google Maps",
            "https://www.google.com/maps/search/?api=1&query={query}",
        ),
        ("Amazon", "https://www.amazon.com/s?k={query}"),
        (
            "Rakuten",
            "https://search.rakuten.co.jp/search/mall/{query}/",
        ),
    ]
    .into_iter()
    .map(|(name, template)| SearchLink {
        name: name.into(),
        template: template.into(),
    })
    .collect()
}

#[derive(uniffi::Record)]
pub struct EmojiMatch {
    pub glyph: String,
    pub name: String,
}

#[uniffi::export]
pub fn search_emoji(query: String) -> Vec<EmojiMatch> {
    const LIMIT: usize = 100;
    let term = query.trim().trim_matches(':').to_lowercase();
    let mut matches: Vec<_> = emojis::iter()
        .filter_map(|emoji| {
            let name = emoji.name().to_lowercase();
            let score = if emoji.as_str() == term
                || name == term
                || emoji.shortcodes().any(|alias| alias == term)
            {
                0
            } else if name.starts_with(&term) {
                1
            } else if name.contains(&term) || emoji.shortcodes().any(|alias| alias.contains(&term))
            {
                2
            } else {
                return None;
            };
            Some((score, emoji))
        })
        .collect();
    matches.sort_by_key(|(score, _)| *score);
    matches
        .into_iter()
        .take(LIMIT)
        .map(|(_, emoji)| EmojiMatch {
            glyph: emoji.as_str().to_owned(),
            name: emoji.name().to_owned(),
        })
        .collect()
}

#[cfg(test)]
mod emoji_tests {
    use super::*;

    #[test]
    fn finds_named_and_aliased_emoji() {
        for query in ["Rocket", ":rocket:", "🚀"] {
            assert_eq!(search_emoji(query.into())[0].glyph, "🚀");
        }
        assert_eq!(search_emoji(":tada:".into())[0].glyph, "🎉");
        assert!(search_emoji("no-such-emoji-name".into()).is_empty());
    }
}
