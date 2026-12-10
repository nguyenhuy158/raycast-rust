use serde::{Deserialize, Serialize};

const MAX_MINUTES: u16 = 24 * 60;
const SECONDS_PER_MINUTE: i64 = 60;

#[derive(Serialize, Deserialize)]
struct FocusPlan {
    goal: String,
    minutes: Option<u16>,
    started_at: i64,
    #[serde(default)]
    paused_at: Option<i64>,
}

#[derive(uniffi::Record)]
pub struct FocusProgress {
    pub goal: String,
    pub paused: bool,
    pub minutes: Option<u16>,
    pub remaining_seconds: Option<u64>,
}

impl FocusPlan {
    fn progress(&self, now: i64) -> Option<FocusProgress> {
        if self.goal.trim().is_empty() {
            return None;
        }
        let remaining_seconds = match self.minutes {
            None => None,
            Some(minutes @ 1..=MAX_MINUTES) => {
                let duration = i64::from(minutes) * SECONDS_PER_MINUTE;
                let elapsed = self
                    .paused_at
                    .unwrap_or(now)
                    .saturating_sub(self.started_at)
                    .max(0);
                if elapsed >= duration {
                    return None;
                }
                Some((duration - elapsed) as u64)
            }
            _ => return None,
        };
        Some(FocusProgress {
            goal: self.goal.clone(),
            paused: self.paused_at.is_some(),
            minutes: self.minutes,
            remaining_seconds,
        })
    }
}

#[uniffi::export]
pub fn start_focus(goal: String, minutes: Option<u16>, now: i64) -> Option<String> {
    let plan = FocusPlan {
        goal: goal.trim().into(),
        minutes,
        started_at: now,
        paused_at: None,
    };
    plan.progress(now)?;
    serde_json::to_string(&plan).ok()
}

#[uniffi::export]
pub fn restore_focus(saved: String, now: i64) -> Option<FocusProgress> {
    serde_json::from_str::<FocusPlan>(&saved)
        .ok()?
        .progress(now)
}

#[uniffi::export]
pub fn edit_focus(saved: String, goal: String, minutes: Option<u16>, now: i64) -> Option<String> {
    let mut plan: FocusPlan = serde_json::from_str(&saved).ok()?;
    plan.progress(now)?;
    plan.goal = goal.trim().into();
    plan.minutes = minutes;
    plan.progress(now)?;
    serde_json::to_string(&plan).ok()
}

#[uniffi::export]
pub fn set_focus_paused(saved: String, paused: bool, now: i64) -> Option<String> {
    let mut plan: FocusPlan = serde_json::from_str(&saved).ok()?;
    plan.progress(now)?;
    match (plan.paused_at, paused) {
        (None, true) => plan.paused_at = Some(now.max(plan.started_at)),
        (Some(start), false) => {
            plan.started_at = plan
                .started_at
                .saturating_add(now.saturating_sub(start).max(0));
            plan.paused_at = None;
        }
        _ => {}
    }
    serde_json::to_string(&plan).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn session_survives_relaunch_and_expires_at_its_deadline() {
        let saved = start_focus("  Finish report  ".into(), Some(5), 100).unwrap();
        let resumed = restore_focus(saved.clone(), 160).unwrap();
        assert_eq!(resumed.goal, "Finish report");
        assert_eq!(resumed.remaining_seconds, Some(240));
        assert_eq!(
            restore_focus(saved.clone(), 90).unwrap().remaining_seconds,
            Some(300)
        );
        assert!(restore_focus(saved, 400).is_none());
        let unlimited = start_focus("Read".into(), None, 100).unwrap();
        assert_eq!(
            restore_focus(unlimited, 100_000).unwrap().remaining_seconds,
            None
        );
        assert!(start_focus(" ".into(), Some(20), 100).is_none());
        assert!(start_focus("Read".into(), Some(0), 100).is_none());
        assert!(start_focus("Read".into(), Some(MAX_MINUTES + 1), 100).is_none());
        assert!(restore_focus("broken".into(), 100).is_none());
    }
}
