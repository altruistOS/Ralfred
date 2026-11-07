//! Settings backend for the in-app preferences (Alfred keeps a Settings
//! window; ours is an overlay in the same panel, opened with Cmd+, — the
//! macOS convention). All state lives in Config, so the CLI and the GUI see
//! the same values; this module just presents them as a JSON document.

use crate::config::Config;
use serde_json::{json, Value};

pub fn schema() -> Value {
    // The default-engine dropdown is built from the user's own keyword map, so
    // it can never name an engine that does not exist.
    let cfg = Config::load();
    let mut keys: Vec<String> = cfg.web_search.keys().cloned().collect();
    keys.sort();
    let mut engines: Vec<Value> = vec![json!({"value": "", "label": "Google (built-in)"})];
    for k in &keys {
        let url = cfg.web_search.get(k).cloned().unwrap_or_default();
        engines.push(json!({
            "value": k,
            "label": format!("{} — {}", crate::router::engine_name(k, &url), k),
        }));
    }
    json!({
        "sections": [
            {"id": "general", "title": "General", "fields": [
                {"key": "hotkey", "type": "string", "label": "Show/hide hotkey",
                 "hint": "ALT+CTRL+SPACE, CMD+OPT+K, …", "restart": true},
                {"key": "launch_mode", "type": "string", "label": "On launch",
                 "hint": "\"panel\" opens the search box; \"silent\" starts in the menu bar", "restart": true,
                 "options": ["panel", "silent"]},
                {"key": "launch_at_login", "type": "bool", "label": "Start at login",
                 "hint": "registers the launchd agent", "restart": true},
            ]},
            {"id": "appearance", "title": "Appearance", "fields": [
                {"key": "theme", "type": "select", "label": "Theme",
                 "options": ["alfred-dark", "alfred-light", "midnight"]},
                {"key": "translucent", "type": "bool", "label": "Translucency (frosted glass)",
                 "hint": "macOS vibrancy blur behind the panel"},
            ]},
            {"id": "features", "title": "Features", "fields": [
                {"key": "auto_expand_snippets", "type": "bool", "label": "Snippet auto expansion"},
                {"key": "max_results", "type": "int", "label": "Max results", "min": 5, "max": 50},
                {"key": "clipboard_max_items", "type": "int", "label": "Clipboard history size", "min": 50, "max": 1000},
            ]},
            {"id": "defaultsearch", "title": "Default Results", "fields": [
                {"key": "default_scope", "type": "list", "label": "Application search scope",
                 "hint": "where .app bundles are looked up (Alfred's Default Results scope)"},
                {"key": "file_roots", "type": "list", "label": "File search folders",
                 "hint": "one path per line, ~ allowed — searched by ' , open, find, in"},
            ]},
            {"id": "websearch", "title": "Web Search", "fields": [
                {"key": "default_web_search", "type": "select", "label": "Default fallback engine",
                 "hint": "Enter searches with this engine when nothing matches", "options": engines},
                {"key": "web_search", "type": "map", "label": "Keyword → URL template",
                 "hint": "use {query} in the URL"},
            ]},
        ]
    })
}

pub fn get() -> Value {
    let cfg = Config::load();
    let install_loaded = crate::install::status().starts_with("installed");
    json!({
        "hotkey": cfg.hotkey,
        "launch_at_login": install_loaded,
        "launch_mode": cfg.launch_mode.clone(),
        "theme": cfg.theme,
        "translucent": cfg.translucent,
        "auto_expand_snippets": cfg.auto_expand_snippets,
        "max_results": cfg.max_results,
        "clipboard_max_items": cfg.clipboard_max_items,
        "default_scope": cfg.default_scope,
        "file_roots": cfg.file_roots,
        "web_search": cfg.web_search,
        "default_web_search": cfg.default_web_search,
        "version": env!("CARGO_PKG_VERSION"),
    })
}

/// PATCH partial settings. Returns Err(reason) on invalid input; valid
/// changes persist to Config (and register/unregister the login item).
pub fn patch(body: &Value) -> Result<(), String> {
    let mut cfg = Config::load();
    if let Some(h) = body.get("hotkey").and_then(|v| v.as_str()) {
        crate::hotkey::parse_combo(h).map_err(|e| format!("bad hotkey: {e}"))?;
        cfg.hotkey = h.to_string();
    }
    if let Some(m) = body.get("launch_mode").and_then(|v| v.as_str()) {
        if m != "panel" && m != "silent" {
            return Err("launch_mode must be panel or silent".into());
        }
        cfg.launch_mode = m.to_string();
    }
    if let Some(t) = body.get("theme").and_then(|v| v.as_str()) {
        if !["alfred-dark", "alfred-light", "midnight"].contains(&t) {
            return Err("unknown theme".into());
        }
        cfg.theme = t.to_string();
    }
    if let Some(v) = body.get("translucent").and_then(|v| v.as_bool()) {
        cfg.translucent = v;
    }
    if let Some(v) = body.get("auto_expand_snippets").and_then(|v| v.as_bool()) {
        cfg.auto_expand_snippets = v;
    }
    if let Some(v) = body.get("max_results").and_then(|v| v.as_u64()) {
        if !(5..=50).contains(&v) {
            return Err("max_results out of range".into());
        }
        cfg.max_results = v as usize;
    }
    if let Some(v) = body.get("clipboard_max_items").and_then(|v| v.as_u64()) {
        cfg.clipboard_max_items = v.clamp(50, 10000) as usize;
    }
    if let Some(list) = body.get("default_scope").and_then(|v| v.as_array()) {
        let mut v = Vec::new();
        for p in list {
            if let Some(s) = p.as_str() {
                v.push(s.to_string());
            }
        }
        cfg.default_scope = v;
    }
    // The file index reads `file_roots` (src/index.rs `roots()`), not
    // `default_scope` — a folder added to the application scope must not be
    // expected to appear in quick search results.
    if let Some(list) = body.get("file_roots").and_then(|v| v.as_array()) {
        let mut v = Vec::new();
        for p in list {
            if let Some(s) = p.as_str() {
                if !s.trim().is_empty() {
                    v.push(s.trim().to_string());
                }
            }
        }
        cfg.file_roots = v;
    }
    if let Some(map) = body.get("web_search").and_then(|v| v.as_object()) {
        let mut m = std::collections::HashMap::new();
        for (k, u) in map {
            if let (ks, Some(us)) = (k.as_str(), u.as_str()) {
                // only the keyword shape is validated — a scheme-less URL is
                // legal here (the router upgrades it to https://); rejecting
                // "http-only" URLs silently dropped whole settings PATCHes,
                // which is why a "BB" row could never stick
                if ks.contains(' ') {
                    return Err(format!("bad web keyword: {ks}"));
                }
                let url = if us.starts_with("www.") {
                    format!("https://{us}")
                } else {
                    us.to_string()
                };
                m.insert(ks.to_string(), url);
            }
        }
        cfg.web_search = m;
    }
    if let Some(v) = body.get("default_web_search").and_then(|v| v.as_str()) {
        let v = v.trim();
        // Validated after the map patch above, so a PATCH that adds the keyword
        // and selects it in the same body works.
        if !v.is_empty() && !cfg.web_search.contains_key(v) {
            return Err(format!(
                "default_web_search must be a keyword of web_search (got '{v}')"
            ));
        }
        cfg.default_web_search = v.to_string();
    }
    if let Some(lal) = body.get("launch_at_login").and_then(|v| v.as_bool()) {
        let _ = if lal {
            crate::install::install(&cfg.hotkey.clone())
        } else {
            crate::install::uninstall()
        };
    }
    cfg.save().map_err(|e| format!("save: {e}"))?;
    Ok(())
}
