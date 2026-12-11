mod calculator;
mod calendar_days;
mod clipboard_import;
mod time_zones;
pub use clipboard_import::{RaycastClipBatch, RaycastClipItem, RaycastClipRow, RaycastExportError};
mod catalog;
mod file_search;
mod focus;
mod meeting;
mod quick_ai;
mod screenshots;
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

    pub fn application_index(&self, path: String) -> Option<u64> {
        self.apps
            .iter()
            .position(|app| app.path == std::path::Path::new(&path))
            .map(|index| index as u64)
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
    pub group: String,
}

fn emoji_group(group: emojis::Group) -> &'static str {
    use emojis::Group::*;
    match group {
        SmileysAndEmotion => "Smileys & Emotion",
        PeopleAndBody => "People & Body",
        AnimalsAndNature => "Animals & Nature",
        FoodAndDrink => "Food & Drink",
        TravelAndPlaces => "Travel & Places",
        Activities => "Activities",
        Objects => "Objects",
        Symbols => "Symbols",
        Flags => "Flags",
    }
}

#[uniffi::export]
pub fn emoji_groups() -> Vec<String> {
    emojis::Group::iter()
        .map(|group| emoji_group(group).to_owned())
        .collect()
}

#[uniffi::export]
pub fn emoji_tones(glyph: String) -> Vec<String> {
    const DARK: u8 = emojis::SkinTone::Dark as u8;
    emojis::get(&glyph)
        .and_then(|emoji| emoji.skin_tones())
        .into_iter()
        .flatten()
        .filter(|emoji| emoji.skin_tone().is_some_and(|tone| (tone as u8) <= DARK))
        .map(|emoji| emoji.as_str().to_owned())
        .collect()
}

fn emoji_keywords() -> &'static std::collections::HashMap<&'static str, &'static str> {
    static WORDS: std::sync::OnceLock<std::collections::HashMap<&str, &str>> =
        std::sync::OnceLock::new();
    WORDS.get_or_init(|| {
        include_str!("../data/emoji/en.tsv")
            .lines()
            .filter_map(|line| {
                let (symbol, words) = line.split_once('\t')?;
                Some((emojis::get(symbol)?.as_str(), words))
            })
            .collect()
    })
}

fn unicode_symbols() -> &'static Vec<(&'static str, &'static str, &'static str)> {
    static CATALOG: std::sync::OnceLock<Vec<(&str, &str, &str)>> = std::sync::OnceLock::new();
    CATALOG.get_or_init(|| {
        include_str!("../data/emoji/symbols.tsv")
            .lines()
            .filter_map(|line| {
                let (glyph, description) = line.split_once('\t')?;
                let (name, aliases) = description.split_once('\t').unwrap_or((description, ""));
                (emojis::get(glyph).is_none_or(|emoji| emoji.as_str() != glyph))
                    .then_some((glyph, name, aliases))
            })
            .collect()
    })
}

#[uniffi::export]
pub fn search_emoji(query: String) -> Vec<EmojiMatch> {
    let term = query.trim().trim_matches(':').to_lowercase();
    let keywords = emoji_keywords();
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
            } else if name.contains(&term)
                || emoji.shortcodes().any(|alias| alias.contains(&term))
                || emoji_group(emoji.group()).to_lowercase().contains(&term)
                || keywords
                    .get(emoji.as_str())
                    .is_some_and(|words| words.split(" | ").any(|word| word == term))
            {
                2
            } else {
                return None;
            };
            Some((
                score,
                emoji.as_str(),
                emoji.name(),
                emoji_group(emoji.group()),
            ))
        })
        .collect();
    let symbol_term = query.trim().to_lowercase();
    let group = emoji_group(emojis::Group::Symbols);
    for &(glyph, name, aliases) in unicode_symbols() {
        let score = if glyph == symbol_term || name == symbol_term {
            0
        } else if name.starts_with(&symbol_term)
            || aliases.split(" | ").any(|alias| alias == symbol_term)
        {
            1
        } else if name.contains(&symbol_term)
            || aliases.contains(&symbol_term)
            || group.eq_ignore_ascii_case(&symbol_term)
        {
            2
        } else {
            continue;
        };
        matches.push((score, glyph, name, group));
    }
    matches.sort_by_key(|(score, ..)| *score);
    matches
        .into_iter()
        .map(|(_, glyph, name, group)| EmojiMatch {
            glyph: glyph.to_owned(),
            group: group.to_owned(),
            name: name.to_owned(),
        })
        .collect()
}

#[cfg(test)]
mod emoji_tests {
    use super::*;

    #[test]
    fn searches_unicode_names_glyphs_and_aliases() {
        for (query, glyph) in [
            ("RIGHTWARDS ARROW", "→"),
            ("plus minus", "±"),
            ("≠", "≠"),
            ("place of interest sign", "⌘"),
            ("EM DASH", "—"),
        ] {
            let found = search_emoji(query.into());
            assert_eq!(found[0].glyph, glyph);
            assert_eq!(found[0].group, "Symbols");
        }
        let catalog = search_emoji(String::new());
        let unique: std::collections::HashSet<_> = catalog.iter().map(|item| &item.glyph).collect();
        assert_eq!(unique.len(), catalog.len());
        assert!(emoji_tones("±".into()).is_empty());
    }

    #[test]
    fn finds_named_and_aliased_emoji() {
        for query in ["Rocket", ":rocket:", "🚀"] {
            assert_eq!(search_emoji(query.into())[0].glyph, "🚀");
        }
        assert_eq!(search_emoji(":tada:".into())[0].glyph, "🎉");
        assert!(search_emoji("no-such-emoji-name".into()).is_empty());
        let rockets = search_emoji("rocket".into());
        assert_eq!(rockets[0].glyph, "🚀");
        assert!(rockets.iter().any(|emoji| emoji.glyph == "🧑‍🚀"));
        assert!(search_emoji("flags".into()).len() > 100);
        assert!(search_emoji("".into())
            .iter()
            .any(|emoji| emoji.glyph == "🚀"));
        assert_eq!(
            emoji_tones("👋".into()),
            ["👋", "👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"]
        );
        assert!(emoji_tones("🚀".into()).is_empty());
    }
}
