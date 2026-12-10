use aes_gcm::{
    aead::{consts::U16, Aead, KeyInit},
    aes::Aes256,
    AesGcm, Nonce,
};
use flate2::read::GzDecoder;
use serde::Deserialize;
use serde_json::Value;
use std::{fs::File, io::Read};
use zeroize::Zeroizing;

const SIGNATURE: &[u8] = b"RAYCFG3\n";
const SCHEMA: u8 = 3;
const MIB: usize = 1024 * 1024;
const HEADER_LIMIT: usize = MIB;
const EXPORT_LIMIT: usize = 128 * MIB;
const ITEM_LIMIT: usize = 16 * MIB;
const SALT_BYTES: usize = 16;
const NONCE_BYTES: usize = 16;
const KEY_BYTES: usize = 32;
const LOG_N: u8 = 14;
const BLOCK_SIZE: u32 = 8;
const PARALLELISM: u32 = 1;
const TEXT_MIME: &str = "text/plain";
const HTML_MIME: &str = "text/html";
const RTF_MIME: &str = "text/rtf";
const APPLICATION_RTF: &str = "application/rtf";
const RTF_PREFIX: &str = r"{\rtf";

#[derive(Debug, uniffi::Error, thiserror::Error)]
pub enum RaycastExportError {
    #[error("Choose a Raycast v2 RAYCFG3 export.")]
    Format,
    #[error("The export is unreadable, corrupt or unsupported.")]
    Invalid,
    #[error("The export exceeds the import size limit.")]
    TooLarge,
    #[error("The export passphrase is incorrect or the encrypted content was modified.")]
    Authentication,
    #[error("The export does not contain Clipboard History.")]
    NoClipboard,
}

#[derive(uniffi::Record)]
pub struct RaycastClipItem {
    pub text: Option<String>,
    pub html: Option<String>,
    pub rtf: Option<String>,
}

#[derive(uniffi::Record)]
pub struct RaycastClipRow {
    pub items: Vec<RaycastClipItem>,
    pub pinned: bool,
    pub created_at: String,
}

#[derive(uniffi::Record)]
pub struct RaycastClipBatch {
    pub rows: Vec<RaycastClipRow>,
    pub partial: u64,
    pub skipped: u64,
    pub skipped_pins: u64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Header {
    schema_version: u8,
    encryption: Encryption,
}

#[derive(Deserialize)]
struct Encryption {
    iv: String,
    salt: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Export {
    clipboard_history: Option<History>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct History {
    clipboard_entries: Vec<Value>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Entry {
    #[serde(default)]
    pinned: bool,
    #[serde(default)]
    created_at: String,
    items: Vec<Item>,
}

#[derive(Deserialize)]
struct Item {
    representations: Vec<Representation>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Representation {
    mime_type: String,
    content: String,
    content_type: Option<String>,
}

fn bounded(reader: impl Read, limit: usize) -> Result<Zeroizing<Vec<u8>>, RaycastExportError> {
    let mut bytes = Zeroizing::new(Vec::new());
    reader
        .take(limit as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| RaycastExportError::Invalid)?;
    if bytes.len() > limit {
        return Err(RaycastExportError::TooLarge);
    }
    Ok(bytes)
}

fn decode(raw: &[u8], password: &[u8]) -> Result<RaycastClipBatch, RaycastExportError> {
    let body = raw
        .strip_prefix(SIGNATURE)
        .ok_or(RaycastExportError::Format)?;
    let (length, body) = body
        .split_at_checked(size_of::<u32>())
        .ok_or(RaycastExportError::Invalid)?;
    let length =
        u32::from_le_bytes(length.try_into().map_err(|_| RaycastExportError::Invalid)?) as usize;
    if length > HEADER_LIMIT {
        return Err(RaycastExportError::TooLarge);
    }
    let (header, encrypted) = body
        .split_at_checked(length)
        .ok_or(RaycastExportError::Invalid)?;
    let header: Header = serde_json::from_slice(&bounded(GzDecoder::new(header), HEADER_LIMIT)?)
        .map_err(|_| RaycastExportError::Invalid)?;
    if header.schema_version != SCHEMA {
        return Err(RaycastExportError::Format);
    }
    let mut salt = [0; SALT_BYTES];
    let mut nonce = [0; NONCE_BYTES];
    hex::decode_to_slice(header.encryption.salt, &mut salt)
        .map_err(|_| RaycastExportError::Invalid)?;
    hex::decode_to_slice(header.encryption.iv, &mut nonce)
        .map_err(|_| RaycastExportError::Invalid)?;
    let params = scrypt::Params::new(LOG_N, BLOCK_SIZE, PARALLELISM, KEY_BYTES)
        .map_err(|_| RaycastExportError::Invalid)?;
    let mut key = Zeroizing::new([0; KEY_BYTES]);
    scrypt::scrypt(password, &salt, &params, key.as_mut())
        .map_err(|_| RaycastExportError::Invalid)?;
    let cipher = AesGcm::<Aes256, U16>::new_from_slice(key.as_ref())
        .map_err(|_| RaycastExportError::Invalid)?;
    let compressed = Zeroizing::new(
        cipher
            .decrypt(Nonce::from_slice(&nonce), encrypted)
            .map_err(|_| RaycastExportError::Authentication)?,
    );
    let json = bounded(GzDecoder::new(compressed.as_slice()), EXPORT_LIMIT)?;
    let export: Export = serde_json::from_slice(&json).map_err(|_| RaycastExportError::Invalid)?;
    let history = export
        .clipboard_history
        .ok_or(RaycastExportError::NoClipboard)?;
    let mut batch = RaycastClipBatch {
        rows: Vec::new(),
        partial: 0,
        skipped: 0,
        skipped_pins: 0,
    };
    for value in history.clipboard_entries {
        let pinned = value
            .get("pinned")
            .and_then(Value::as_bool)
            .unwrap_or_default();
        match serde_json::from_value::<Entry>(value)
            .ok()
            .and_then(text_row)
        {
            Some((row, simplified)) => {
                batch.rows.push(row);
                batch.partial += u64::from(simplified);
            }
            None => {
                batch.skipped += 1;
                batch.skipped_pins += u64::from(pinned);
            }
        }
    }
    Ok(batch)
}

fn text_row(entry: Entry) -> Option<(RaycastClipRow, bool)> {
    if entry.items.is_empty() {
        return None;
    }
    let mut items = Vec::with_capacity(entry.items.len());
    let mut bytes: usize = 0;
    let mut simplified = false;
    for item in entry.items {
        let mut clip = RaycastClipItem {
            text: None,
            html: None,
            rtf: None,
        };
        for rep in item.representations {
            if rep.content.is_empty()
                || !matches!(rep.content_type.as_deref(), None | Some("text" | "string"))
            {
                simplified = true;
                continue;
            }
            let mime = rep.mime_type.split(';').next()?.trim().to_ascii_lowercase();
            let slot = match mime.as_str() {
                TEXT_MIME => &mut clip.text,
                HTML_MIME => &mut clip.html,
                RTF_MIME | APPLICATION_RTF
                    if rep.content.starts_with(RTF_PREFIX) && rep.content.is_ascii() =>
                {
                    &mut clip.rtf
                }
                _ => {
                    simplified = true;
                    continue;
                }
            };
            if slot.is_some() {
                simplified = true;
                continue;
            }
            bytes = bytes.checked_add(rep.content.len())?;
            if bytes > ITEM_LIMIT {
                return None;
            }
            *slot = Some(rep.content);
        }
        if clip.text.is_none() && clip.html.is_none() && clip.rtf.is_none() {
            return None;
        }
        items.push(clip);
    }
    Some((
        RaycastClipRow {
            pinned: entry.pinned,
            created_at: entry.created_at,
            items,
        },
        simplified,
    ))
}

#[uniffi::export]
pub fn read_raycast_clipboard_export(
    path: String,
    passphrase: String,
) -> Result<RaycastClipBatch, RaycastExportError> {
    let password = Zeroizing::new(passphrase);
    let file = File::open(path).map_err(|_| RaycastExportError::Invalid)?;
    if !file
        .metadata()
        .map_err(|_| RaycastExportError::Invalid)?
        .is_file()
    {
        return Err(RaycastExportError::Invalid);
    }
    decode(&bounded(file, EXPORT_LIMIT)?, password.as_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    const FIXTURE: &[u8] = include_bytes!("../tests/clipboard/raycast-v2-fixture.rayconfig");
    const PASSWORD: &[u8] = b"fixture-clipboard";

    #[test]
    fn imports_grouped_history_and_accounts_for_unsupported_pins() {
        let batch = decode(FIXTURE, PASSWORD).unwrap();
        assert_eq!(batch.rows.len(), 2);
        assert!(batch.rows[0].pinned);
        assert_eq!(
            batch.rows[0].items[1].text.as_deref(),
            Some("Fixture second")
        );
        assert!(!batch.rows[1].pinned);
        assert_eq!((batch.skipped, batch.skipped_pins), (1, 1));
    }

    #[test]
    fn imports_inline_plain_text_from_rich_items_and_skips_external_paths() {
        let entry = serde_json::from_value(serde_json::json!({
            "items": [{"representations": [
                {"mimeType": "text/plain", "contentType":"url", "content":"/fixture/external"},
                {"mimeType": "text/html", "content":"<b>fixture</b>"},
                {"mimeType": "text/plain", "content":"fixture"}
            ]}]
        }))
        .unwrap();
        let (row, simplified) = text_row(entry).unwrap();
        assert!(simplified);
        assert_eq!(row.items[0].html.as_deref(), Some("<b>fixture</b>"));
        assert_eq!(row.items[0].text.as_deref(), Some("fixture"));
    }

    #[test]
    fn rejects_bad_password_and_tampered_export() {
        assert!(matches!(
            decode(FIXTURE, b"wrong"),
            Err(RaycastExportError::Authentication)
        ));
        let mut damaged = FIXTURE.to_vec();
        *damaged.last_mut().unwrap() ^= 1;
        assert!(matches!(
            decode(&damaged, PASSWORD),
            Err(RaycastExportError::Authentication)
        ));
        assert!(matches!(
            decode(b"invalid", PASSWORD),
            Err(RaycastExportError::Format)
        ));
        assert!(matches!(
            bounded(&[0; 3][..], 2),
            Err(RaycastExportError::TooLarge)
        ));
    }
}
