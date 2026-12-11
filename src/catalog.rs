use std::{
    ffi::OsStr,
    fs,
    path::{Path, PathBuf},
};

const APPLICATION_ROOTS: &[&str] = &[
    "/Applications",
    "/System/Applications",
    "/System/Library/CoreServices/Applications",
];
const FINDER_BUNDLE: &str = "/System/Library/CoreServices/Finder.app";
const USER_APPS: &str = "Applications";
const APP_EXTENSION: &str = "app";
const FOLDER_DEPTH: usize = 2;

pub struct App {
    pub name: String,
    pub path: PathBuf,
    key: String,
}

impl App {
    fn from_path(path: PathBuf) -> Option<Self> {
        let name = path.file_stem()?.to_str()?.to_owned();
        Some(Self {
            key: name.to_lowercase(),
            name,
            path,
        })
    }
}

fn scan(folder: &Path, depth: usize, apps: &mut Vec<App>) {
    let Ok(entries) = fs::read_dir(folder) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path
            .file_name()
            .and_then(OsStr::to_str)
            .is_some_and(|n| n.starts_with('.'))
        {
            continue;
        }
        if path.extension() == Some(OsStr::new(APP_EXTENSION)) && path.is_dir() {
            apps.extend(App::from_path(path));
        } else if depth > 0
            && path.extension().is_none()
            && entry.file_type().is_ok_and(|t| t.is_dir())
        {
            scan(&path, depth - 1, apps);
        }
    }
}

pub fn installed() -> Vec<App> {
    let mut apps = Vec::new();
    let finder = Path::new(FINDER_BUNDLE);
    if finder.is_dir() {
        apps.extend(App::from_path(finder.to_owned()));
    }
    for root in APPLICATION_ROOTS {
        scan(Path::new(root), FOLDER_DEPTH, &mut apps);
    }
    if let Some(home) = std::env::var_os("HOME") {
        scan(
            &PathBuf::from(home).join(USER_APPS),
            FOLDER_DEPTH,
            &mut apps,
        )
    }
    apps.sort_by(|a, b| a.key.cmp(&b.key).then(a.path.cmp(&b.path)));
    apps
}

#[derive(PartialEq, Eq, PartialOrd, Ord)]
enum Rank {
    Exact,
    Prefix,
    Contains,
    Subsequence,
}

pub fn search(apps: &[App], input: &str) -> Vec<usize> {
    search_keys(apps.iter().map(|app| app.key.as_str()), input)
}

pub fn search_keys<'a>(keys: impl ExactSizeIterator<Item = &'a str>, input: &str) -> Vec<usize> {
    let query = input.trim().to_lowercase();
    if query.is_empty() {
        return (0..keys.len()).collect();
    }
    let mut matches = Vec::new();
    for (index, key) in keys.enumerate() {
        let rank = if key == query {
            Rank::Exact
        } else if key.starts_with(&query) {
            Rank::Prefix
        } else if key.contains(&query) {
            Rank::Contains
        } else {
            let mut letters = key.chars();
            if !query.chars().all(|q| letters.any(|c| c == q)) {
                continue;
            }
            Rank::Subsequence
        };
        matches.push((rank, index));
    }
    matches.sort_unstable();
    matches.into_iter().map(|(_, i)| i).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn keyboard_results() {
        let apps: Vec<_> = [
            "Music Control.app",
            "Apple Music.app",
            "Music.app",
            "My USB Interface Console.app",
        ]
        .into_iter()
        .filter_map(|s| App::from_path(s.into()))
        .collect();
        assert_eq!(search(&apps, " MUSIC "), [2, 0, 1, 3]);
        assert!(search(&apps, "missing").is_empty());
        assert_eq!(search(&apps, ""), [0, 1, 2, 3]);
    }
    #[test]
    fn benchmark_installed_app_search() {
        use std::{hint::black_box, time::Instant};
        const QUERIES: &[&str] = &["a", "ca", "calc", "sfr", "zzzzzzzz"];
        const SAMPLES: usize = 2000;
        let start = Instant::now();
        let apps = installed();
        let discovery = start.elapsed();
        let mut samples = Vec::with_capacity(SAMPLES);
        for query in QUERIES.iter().cycle().take(SAMPLES) {
            let start = Instant::now();
            black_box(search(black_box(&apps), black_box(query)));
            samples.push(start.elapsed());
        }
        samples.sort_unstable();
        eprintln!(
            "apps={} index={discovery:?} samples={SAMPLES} p50={:?} p95={:?}",
            apps.len(),
            samples[SAMPLES / 2],
            samples[SAMPLES * 95 / 100]
        );
    }
}
