use serde::Deserialize;
use std::collections::BTreeSet;

#[derive(Default, Deserialize)]
struct Origin {
    remote_model: Option<String>,
    remote_host: Option<String>,
}

impl Origin {
    fn local(&self) -> bool {
        [&self.remote_model, &self.remote_host]
            .iter()
            .all(|field| field.as_deref().unwrap_or_default().is_empty())
    }
}

#[derive(Deserialize)]
struct Tag {
    name: String,
    #[serde(flatten)]
    origin: Origin,
}

#[derive(Deserialize)]
struct Inventory {
    models: Vec<Tag>,
}

#[derive(Deserialize)]
struct ModelDetails {
    format: String,
}

#[derive(Deserialize)]
struct ModelInfo {
    #[serde(flatten)]
    origin: Origin,
    details: ModelDetails,
    capabilities: Option<Vec<String>>,
}

#[uniffi::export]
pub fn quick_ai_models(data: Vec<u8>) -> Option<Vec<String>> {
    let inventory: Inventory = serde_json::from_slice(&data).ok()?;
    let names: BTreeSet<_> = inventory
        .models
        .into_iter()
        .filter(|tag| {
            let name = tag.name.to_ascii_lowercase();
            let base = name.strip_suffix(":latest").unwrap_or(&name);
            tag.origin.local()
                && !base.is_empty()
                && !base.ends_with(":cloud")
                && !base.ends_with("-cloud")
        })
        .map(|tag| tag.name)
        .collect();
    Some(names.into_iter().collect())
}

#[uniffi::export]
pub fn quick_ai_local_completion(data: Vec<u8>) -> bool {
    serde_json::from_slice::<ModelInfo>(&data).is_ok_and(|info| {
        info.origin.local()
            && !info.details.format.is_empty()
            && info
                .capabilities
                .is_none_or(|caps| caps.iter().any(|cap| cap == "completion"))
    })
}

#[derive(uniffi::Enum)]
pub enum QuickAiFrame {
    Answer { content: String, done: bool },
    Failure { message: String },
}

#[derive(Deserialize)]
struct Message {
    content: String,
}

#[derive(Deserialize)]
struct Frame {
    error: Option<String>,
    message: Option<Message>,
    done: Option<bool>,
}

#[uniffi::export]
pub fn quick_ai_frame(line: String) -> Option<QuickAiFrame> {
    let frame: Frame = serde_json::from_str(&line).ok()?;
    if let Some(message) = frame.error {
        return Some(QuickAiFrame::Failure { message });
    }
    let done = frame.done?;
    let content = match frame.message {
        Some(message) => message.content,
        None if done => String::new(),
        None => return None,
    };
    Some(QuickAiFrame::Answer { content, done })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn filters_remote_models_and_requires_a_complete_stream_frame() {
        let tags = br#"{"models":[{"name":"writing"},{"name":"writing"},{"name":"alias","remote_host":"https://example.invalid"},{"name":"demo:cloud"},{"name":"demo:8b-cloud"},{"name":"demo-cloud:latest"}]}"#;
        assert_eq!(quick_ai_models(tags.to_vec()), Some(vec!["writing".into()]));
        assert!(quick_ai_local_completion(
            br#"{"details":{"format":"gguf"},"capabilities":["completion"]}"#.to_vec()
        ));
        for show in [
            r#"{"details":{"format":"gguf"},"remote_model":"alias"}"#,
            r#"{"details":{"format":"gguf"},"capabilities":["embedding"]}"#,
            "{}",
        ] {
            assert!(!quick_ai_local_completion(show.as_bytes().to_vec()));
        }
        assert!(
            matches!(quick_ai_frame(r#"{"message":{"content":"part"},"done":false}"#.into()), Some(QuickAiFrame::Answer { content, done:false }) if content == "part")
        );
        assert!(matches!(
            quick_ai_frame(r#"{"done":true}"#.into()),
            Some(QuickAiFrame::Answer { done: true, .. })
        ));
        assert!(matches!(
            quick_ai_frame(r#"{"error":"model lost"}"#.into()),
            Some(QuickAiFrame::Failure { .. })
        ));
        assert!(quick_ai_frame(r#"{"done":false}"#.into()).is_none());
    }
}
