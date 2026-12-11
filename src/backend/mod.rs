//! Application policy and state belong here, not in the Qt presentation adapter.
pub mod addons;
pub mod background;
pub mod catalog;
pub mod ffi;
mod failure;
mod http;
pub mod images;
mod local_preview;
pub mod locale;
pub mod manager;
pub mod permissions;
pub mod popularity;
pub mod preferences;
pub mod process;
pub mod progress;
pub mod recovery;
pub mod repositories;
pub mod sizes;
pub mod source_removal;
pub mod sources;
pub mod storage;
pub mod transaction;
pub mod updates;

use serde_json::Value;
pub fn text<'a>(value: &'a Value, key: &str) -> &'a str {
    value[key].as_str().unwrap_or("")
}
pub fn flag(value: &Value, key: &str) -> bool {
    value[key].as_bool().unwrap_or(false)
}
pub fn number(value: &Value, key: &str) -> u64 {
    value[key]
        .as_u64()
        .or_else(|| {
            value[key]
                .as_f64()
                .filter(|n| n.is_finite() && *n >= 0.0)
                .map(|n| n as u64)
        })
        .unwrap_or(0)
}
pub fn rows(value: &Value) -> &[Value] {
    value.as_array().map(Vec::as_slice).unwrap_or(&[])
}
pub fn normalized_id(id: &str) -> &str {
    // Some canonical Flatpak IDs, notably org.telegram.desktop, end in
    // .desktop. Only treat it as a launcher suffix if a valid ID remains.
    id.strip_suffix(".desktop")
        .filter(|candidate| valid_id(candidate))
        .unwrap_or(id)
}
pub fn ref_id(reference: &str) -> Option<&str> {
    let mut parts = reference.split('/');
    let kind = parts.next()?;
    let id = parts.next()?;
    let arch = parts.next()?;
    let branch = parts.next()?;
    (parts.next().is_none() && matches!(kind, "app" | "runtime")
        && valid_id(id) && !arch.is_empty() && !branch.is_empty()).then_some(id)
}
pub fn app_id(app: &Value) -> &str {
    for field in ["installedRef", "flatpakRef"] {
        if let Some(id) = ref_id(text(app, field)) { return id; }
    }
    let id = text(app, "id");
    if !text(app, "installedBranch").is_empty() && valid_id(id) { id }
    else { normalized_id(id) }
}
pub fn bytes(value: u64) -> String {
    let (divisor, unit) = if value >= 1073741824 {
        (1073741824.0, "GiB")
    } else {
        (1048576.0, "MiB")
    };
    format!("{} {unit}", locale::decimal(value as f64 / divisor))
}
pub fn valid_id(id: &str) -> bool {
    id.len() <= 255
        && id.split('.').count() >= 3
        && id.split('.').enumerate().all(|(index, part)| {
            !part.is_empty()
                && part
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-')
                && (index != 0 || part.as_bytes()[0].is_ascii_alphabetic() || part.starts_with('_'))
        })
}
pub fn network_state(state: u32, connectivity: u32) -> &'static str {
    match state {
        10 | 20 => "offline",
        30 | 40 => "connecting",
        50 => "local",
        60 | 70 if connectivity == 2 => "portal",
        60 => "limited",
        70 if connectivity == 3 => "limited",
        70 => "online",
        _ => "unknown",
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn desktop_suffix_does_not_truncate_telegram_id() {
        assert_eq!(normalized_id("org.telegram.desktop"), "org.telegram.desktop");
        assert_eq!(normalized_id("org.telegram.desktop.desktop"), "org.telegram.desktop");
        assert_eq!(normalized_id("org.mozilla.firefox.desktop"), "org.mozilla.firefox");
        assert!(valid_id(normalized_id("org.telegram.desktop")));
        assert!(!valid_id("org.telegram"));
    }
    #[test]
    fn canonical_references_preserve_desktop_as_part_of_any_app_id() {
        for id in ["org.telegram.desktop", "org.example.App.desktop", "io.example.desktop.Tool"] {
            let app=serde_json::json!({"id":format!("{id}.desktop"),"flatpakRef":format!("app/{id}/x86_64/stable")});
            assert_eq!(app_id(&app),id);
            let installed=serde_json::json!({"id":id,"installation":"user","installedBranch":"stable"});
            assert_eq!(app_id(&installed),id);
        }
        assert!(ref_id("app/org.telegram.desktop/x86_64/stable/extra").is_none());
        assert!(ref_id("app/not-valid/x86_64/stable").is_none());
    }
    #[test]
    fn lan_is_not_offline() {
        assert_eq!(network_state(50, 1), "local");
        assert_eq!(network_state(60, 3), "limited");
        assert_eq!(network_state(70, 2), "portal");
        assert_eq!(network_state(20, 1), "offline");
        assert_eq!(network_state(0, 0), "unknown");
    }
    #[test]
    fn sizes_are_binary() {
        assert_eq!(bytes(1024 * 1024), "1.00 MiB");
    }
}
