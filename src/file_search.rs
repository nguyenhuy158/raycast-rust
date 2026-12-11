use std::path::Path;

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
