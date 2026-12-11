const PUBLIC_JITSI_HOST: &str = "meet.jit.si";
const PATH_SEPARATOR: char = '/';

#[uniffi::export]
pub fn supported_meeting_route(host: String, path: String) -> bool {
    let host = host.to_ascii_lowercase();
    let route = path.trim_start_matches('/');
    let domain = |base: &str| {
        host == base
            || host
                .strip_suffix(base)
                .is_some_and(|prefix| prefix.ends_with('.'))
    };
    if host == "meet.google.com" {
        let mut groups = route.split('-');
        [3, 4, 3].into_iter().all(|length| {
            groups.next().is_some_and(|part| {
                part.len() == length && part.bytes().all(|c| c.is_ascii_alphabetic())
            })
        }) && groups.next().is_none()
    } else if domain("zoom.us") || domain("zoomgov.com") {
        ["j/", "my/", "wc/join/", "wc/"]
            .iter()
            .any(|p| route.strip_prefix(p).is_some_and(|tail| !tail.is_empty()))
    } else if [
        "teams.microsoft.com",
        "teams.live.com",
        "teams.cloud.microsoft",
    ]
    .contains(&host.as_str())
    {
        ["l/meetup-join/", "meet/"]
            .iter()
            .any(|p| route.strip_prefix(p).is_some_and(|tail| !tail.is_empty()))
    } else if host == PUBLIC_JITSI_HOST {
        let room = path.strip_prefix(PATH_SEPARATOR).unwrap_or_default();
        let room = room.strip_suffix(PATH_SEPARATOR).unwrap_or(room);
        !room.is_empty() && !room.contains(PATH_SEPARATOR)
    } else if domain("webex.com") {
        route.starts_with("meet/") || route.starts_with("join/") || route.contains("/j.php")
    } else {
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn limits_routes_to_supported_conference_hosts() {
        for (host, path, valid) in [
            ("meet.google.com", "/abc-defg-hij", true),
            ("meet.google.com", "/landing", false),
            ("company.zoom.us", "/j/1234567", true),
            ("evilzoom.us", "/j/1234567", false),
            ("zoom.us.attacker.example", "/j/1234567", false),
            ("zoom.us", "/pricing", false),
            ("teams.microsoft.com", "/l/meetup-join/demo", true),
            ("meet.jit.si", "/QuarterlyReview", true),
            ("meet.jit.si", "/Room-With-Spaces/", true),
            ("meet.jit.si", "/", false),
            ("meet.jit.si", "//invalid", false),
            ("meet.jit.si", "/static/file.js", false),
            ("meet.jit.si.example.org", "/Room", false),
            ("example.webex.com", "/meet/demo", true),
        ] {
            assert_eq!(supported_meeting_route(host.into(), path.into()), valid);
        }
    }
}
