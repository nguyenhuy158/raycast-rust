use serde::{Deserialize, Serialize};
use std::{collections::HashSet, fs::File, io::Read};

const MAX_IMPORT_BYTES: u64 = 16 * 1024 * 1024;
const MAX_TEXT_CHARS: usize = 65_536;
const MAX_KEYWORD_UNITS: usize = 64;

#[derive(uniffi::Record, Deserialize, Serialize, Hash, Eq, PartialEq, Clone)]
pub struct TransferSnippet {
    pub name: String,
    pub text: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub keyword: Option<String>,
}

#[derive(uniffi::Record)]
pub struct SnippetImportPlan {
    pub additions: Vec<TransferSnippet>,
    pub duplicates: u64,
    pub occupied_keywords: u64,
}

#[derive(Debug, uniffi::Error, thiserror::Error)]
pub enum SnippetImportError {
    #[error("Could not read the JSON file.")]
    Read,
    #[error("Choose a JSON array with a name and text for every snippet.")]
    Format,
    #[error("The JSON file exceeds the supported size.")]
    Size,
    #[error("A snippet name, body or keyword is invalid.")]
    Invalid,
}

#[uniffi::export]
pub fn encode_snippet_export(rows: Vec<TransferSnippet>) -> Result<Vec<u8>, SnippetImportError> {
    serde_json::to_vec_pretty(&rows).map_err(|_| SnippetImportError::Format)
}

#[uniffi::export]
pub fn preview_snippet_file(
    path: String,
    existing: Vec<TransferSnippet>,
) -> Result<SnippetImportPlan, SnippetImportError> {
    let file = File::open(path).map_err(|_| SnippetImportError::Read)?;
    if !file
        .metadata()
        .map_err(|_| SnippetImportError::Read)?
        .is_file()
    {
        return Err(SnippetImportError::Read);
    }
    let mut data = Vec::new();
    file.take(MAX_IMPORT_BYTES + 1)
        .read_to_end(&mut data)
        .map_err(|_| SnippetImportError::Read)?;
    if data.len() as u64 > MAX_IMPORT_BYTES {
        return Err(SnippetImportError::Size);
    }
    let rows = serde_json::from_slice(&data).map_err(|_| SnippetImportError::Format)?;
    plan(rows, existing)
}

fn plan(
    rows: Vec<TransferSnippet>,
    existing: Vec<TransferSnippet>,
) -> Result<SnippetImportPlan, SnippetImportError> {
    let mut occupied: HashSet<String> = existing.iter().filter_map(|r| r.keyword.clone()).collect();
    let mut known: HashSet<_> = existing.into_iter().collect();
    let mut result = SnippetImportPlan {
        additions: vec![],
        duplicates: 0,
        occupied_keywords: 0,
    };
    for mut row in rows {
        row.keyword = row.keyword.filter(|s| !s.is_empty());
        if row.name.trim().is_empty()
            || row.text.is_empty()
            || row.text.chars().count() > MAX_TEXT_CHARS
            || row.keyword.as_ref().is_some_and(|k| {
                k.encode_utf16().count() > MAX_KEYWORD_UNITS || k.chars().any(char::is_whitespace)
            })
        {
            return Err(SnippetImportError::Invalid);
        }
        if known.contains(&row) {
            result.duplicates += 1;
            continue;
        }
        let collision = row.keyword.as_ref().is_some_and(|k| occupied.contains(k));
        if collision {
            row.keyword = None;
        }
        if !known.insert(row.clone()) {
            result.duplicates += 1;
            continue;
        }
        if collision {
            result.occupied_keywords += 1;
        }
        if let Some(k) = row.keyword.clone() {
            occupied.insert(k);
        }
        result.additions.push(row);
    }
    Ok(result)
}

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
