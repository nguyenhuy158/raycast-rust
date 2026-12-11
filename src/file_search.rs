use ignore::gitignore::{Gitignore, GitignoreBuilder};
use std::collections::HashMap;
use std::path::{Path, PathBuf};

const IGNORE_FILES: [&str; 4] = [".git/info/exclude", ".gitignore", ".ignore", ".rayignore"];

#[uniffi::export]
pub fn allowed_file_indices(paths: Vec<String>, scopes: Vec<String>) -> Vec<u64> {
    let mut rules = HashMap::<PathBuf, Gitignore>::new();
    let scopes: Vec<_> = scopes.iter().map(Path::new).collect();
    paths
        .iter()
        .enumerate()
        .filter_map(|(index, value)| {
            let path = Path::new(value);
            let scope = scopes
                .iter()
                .filter(|scope| path.starts_with(scope))
                .min_by_key(|scope| scope.components().count())?;
            let mut ancestors = Vec::new();
            let mut current = scope.to_path_buf();
            for part in path.strip_prefix(scope).ok()?.components() {
                let matcher = rules.entry(current.clone()).or_insert_with(|| {
                    let mut builder = GitignoreBuilder::new(&current);
                    for name in IGNORE_FILES {
                        let source = current.join(name);
                        if source.is_file() {
                            builder.add(source);
                        }
                    }
                    builder.build().unwrap_or_else(|_| Gitignore::empty())
                });
                if !matcher.is_empty() {
                    ancestors.push(current.clone());
                }
                current.push(part);
                let is_directory = !ancestors.is_empty() && (current != path || path.is_dir());
                if ancestors
                    .iter()
                    .rev()
                    .find_map(|dir| {
                        let matched = rules[dir].matched(&current, is_directory);
                        (!matched.is_none()).then(|| matched.is_ignore())
                    })
                    .unwrap_or(false)
                {
                    return None;
                }
            }
            Some(index as u64)
        })
        .collect()
}

const RESULT_LIMIT: usize = 100;

#[uniffi::export]
pub fn rank_file_paths(paths: Vec<String>, query: String) -> Vec<u64> {
    let term = query.to_lowercase();
    let mut matches: Vec<_> = paths
        .iter()
        .enumerate()
        .filter_map(|(index, path)| {
            let path = Path::new(path);
            if path
                .components()
                .any(|part| part.as_os_str().to_string_lossy().starts_with('.'))
            {
                return None;
            }
            let name = path.file_name()?.to_string_lossy().to_lowercase();
            let rank = if name == term {
                Match::Exact
            } else if name.starts_with(&term) {
                Match::Prefix
            } else if name.contains(&term) {
                Match::Substring
            } else {
                Match::Content
            };
            Some((rank, name, index))
        })
        .collect();
    matches.sort_unstable();
    matches
        .into_iter()
        .take(RESULT_LIMIT)
        .map(|(_, _, index)| index as u64)
        .collect()
}

#[derive(PartialEq, Eq, PartialOrd, Ord)]
enum Match {
    Exact,
    Prefix,
    Substring,
    Content,
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ranks_spotlight_candidates_and_excludes_hidden_paths() {
        let paths = [
            "/home/old-report.pdf",
            "/home/report.txt",
            "/home/.work/report",
            "/home/Report",
            "/home/01-content-only.txt",
        ];
        assert_eq!(
            rank_file_paths(paths.map(String::from).into(), "report".into()),
            [3, 1, 0, 4]
        );
    }
}
