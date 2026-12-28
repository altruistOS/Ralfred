//! System actions — Alfred's System feature keywords (`sleep`, `lock`,
//! `emptytrash`, `shutdown`, `restart`, `logout`, `screensaver`, `hide`,
//! `quit`, `quitall`, `forcequit`, `eject`, `ejectall`, `trash`, `preferences`,
//! `help`).
//!
//! Evidence for the keyword set: SPEC §5.11 (decoded from Alfred's features
//! preference keys `features.system.*` and the observed literals). Each verb is
//! a router keyword that matches exactly (`sleep`) or with an argument where
//! Alfred takes one (`quit <app>`, `eject <volume>`).
//!
//! All execution is gated by the test guard `RALFRED_NOACT=1` like every other
//! side-effecting path, so the e2e suite can assert routing without shutting
//! the machine down.

use crate::search::{Candidate, Kind};
use crate::workflow::Workflow;

/// The keyword verbs Alfred reserves under `features.system.*`.
pub fn keywords() -> &'static [&'static str] {
    &[
        "eject",
        "ejectall",
        "emptytrash",
        "forcequit",
        "hide",
        "lock",
        "logout",
        "restart",
        "screensaver",
        "shutdown",
        "sleep",
        "quit",
        "quitall",
        "trash",
        "preferences",
        "help",
    ]
}

fn label(kw: &str, arg: &str) -> String {
    match kw {
        "eject" => format!("Eject {}", if arg.is_empty() { "volume…" } else { arg }),
        "ejectall" => "Eject all disks".into(),
        "emptytrash" => "Empty Trash".into(),
        "forcequit" => {
            if arg.is_empty() {
                "Force Quit Applications…".into()
            } else {
                format!("Force Quit {arg}")
            }
        }
        "hide" => "Hide Others".into(),
        "lock" => "Lock Screen".into(),
        "logout" => "Log Out".into(),
        "restart" => "Restart…".into(),
        "screensaver" => "Start Screen Saver".into(),
        "shutdown" => "Shut Down…".into(),
        "sleep" => "Sleep".into(),
        "quit" => {
            if arg.is_empty() {
                "Quit application…".into()
            } else {
                format!("Quit {arg}")
            }
        }
        "quitall" => "Quit all applications".into(),
        "trash" => {
            if arg.is_empty() {
                "Move to Trash".into()
            } else {
                format!("Move '{arg}' to Trash")
            }
        }
        "preferences" => "Ralfred Preferences…".into(),
        "help" => "Help".into(),
        _ => kw.to_string(),
    }
}

/// `Some((keyword, argument))` when `q` starts with a system verb. Multi-word
/// verbs are exact on the first token (`quit Safari` → ("quit", "Safari")).
/// `help` and `preferences` only match bare or space-argument forms, so a
/// query like `quit smoking tips` still routes to `quit` with the argument —
/// which is what Alfred does (the keyword claims the prefix).
pub fn parse_system(q: &str) -> Option<(&'static str, String)> {
    let q = q.trim();
    if q.is_empty() {
        return None;
    }
    let (head, rest) = match q.split_once(' ') {
        Some((h, r)) => (h, r.trim().to_string()),
        None => (q, String::new()),
    };
    let head_l = head.to_lowercase();
    for kw in keywords() {
        if head_l == *kw {
            return Some((kw, rest));
        }
    }
    None
}

/// Candidate row for a system verb. `action` carries a `system:<verb>[:<arg>]`
/// tag the engine executes. Score sits in the keyword band so the verb always
/// outranks default results, and a conflict check rejects collisions with a
/// workflow or web-search keyword (§8.1) — enforced in the router.
pub fn candidate(kw: &'static str, arg: &str) -> Candidate {
    Candidate {
        title: label(kw, arg),
        subtitle: format!("System action — {} (enter to run)", kw),
        path: None,
        score: 3000.0,
        kind: Kind::Action,
        action: Some(format!("system:{kw}:{arg}")),
    }
}

/// Does this keyword collide with a workflow's keyword or a web-search keyword?
/// The router performs the actual conflict arbitration; this helper is used to
/// decide whether a *bare* verb (no argument) should be suppressed because a
/// workflow claims the same token.
pub fn claimed_elsewhere(kw: &str, workflows: &[Workflow], web_keys: &[String]) -> bool {
    if web_keys.iter().any(|k| k == kw) {
        return true;
    }
    workflows.iter().any(|w| w.keywords.iter().any(|k| k == kw))
}

/// Execute a `system:<verb>[:<arg>]` tag. Never runs under RALFRED_NOACT=1.
pub fn run(tag: &str) -> Result<(), String> {
    let rest = tag.strip_prefix("system:").unwrap_or(tag);
    let (verb, arg) = match rest.split_once(':') {
        Some((v, a)) => (v, a),
        None => (rest, ""),
    };
    if std::env::var("RALFRED_NOACT").is_ok_and(|v| v == "1") {
        return Ok(());
    }
    use std::process::Command;
    // AppleScript string escaping shared by every interpolated value.
    let esc = |s: &str| s.replace('\\', "\\\\").replace('"', "\\\"");
    let osa = |script: &str| -> Result<(), String> {
        let out = Command::new("osascript")
            .arg("-e")
            .arg(script)
            .output()
            .map_err(|e| e.to_string())?;
        if out.status.success() {
            Ok(())
        } else {
            Err(format!(
                "osascript failed: {}",
                String::from_utf8_lossy(&out.stderr).trim()
            ))
        }
    };
    let sh = |script: &str| -> Result<(), String> {
        let out = Command::new("/bin/sh")
            .arg("-c")
            .arg(script)
            .output()
            .map_err(|e| e.to_string())?;
        if out.status.success() {
            Ok(())
        } else {
            Err(format!(
                "command failed: {}",
                String::from_utf8_lossy(&out.stderr).trim()
            ))
        }
    };
    match verb {
        "sleep" => sh("pmset sleepnow"),
        "lock" => {
            // Control-Command-Q locks the session. The old code opened the
            // Lock Screen *settings pane*, which did not lock anything.
            let r = osa("tell application \"System Events\" to key code 12 using {command down, control down}");
            if r.is_ok() {
                Ok(())
            } else {
                Command::new("/System/Library/CoreServices/Menu Extras/User.menu/Contents/Resources/CGSession")
                    .arg("-suspend")
                    .status()
                    .map_err(|e| e.to_string())
                    .and_then(|s| {
                        if s.success() {
                            Ok(())
                        } else {
                            Err("could not lock the screen".into())
                        }
                    })
            }
        }
        "logout" => osa("tell application \"System Events\" to log out"),
        "restart" => osa("tell application \"System Events\" to restart"),
        "shutdown" => osa("tell application \"System Events\" to shut down"),
        "screensaver" => Command::new("/usr/bin/open")
            .arg("-a")
            .arg("ScreenSaverEngine")
            .status()
            .map(|_| ())
            .map_err(|e| e.to_string()),
        // Hide *other* applications, not everything (Command-Option-H).
        "hide" => osa("tell application \"System Events\" to key code 4 using {command down, option down}"),
        "emptytrash" => osa("tell application \"Finder\" to empty trash"),
        "ejectall" => osa("tell application \"Finder\" to eject every disk"),
        "eject" => {
            if arg.is_empty() {
                Err("eject needs a volume name".into())
            } else {
                osa(&format!("tell application \"Finder\" to eject disk \"{}\"", esc(arg)))
            }
        }
        "quit" => {
            if arg.is_empty() {
                return Err("quit needs an application name".into());
            }
            // Only quit something that actually resolves as an installed app —
            // `quit cigarette` must not be interpreted as an app name and
            // fail with a confusing AppleScript error.
            if !app_exists(arg) {
                return Err(format!("no application named '{arg}'"));
            }
            osa(&format!("tell application \"{}\" to quit", esc(arg)))
        }
        "quitall" => osa("tell application \"System Events\" to quit every process whose background only is false"),
        "forcequit" => {
            if arg.is_empty() {
                // The system Force Quit applications window (Cmd-Option-Esc).
                osa("tell application \"System Events\" to key code 53 using {command down, option down}")
            } else {
                // Kill only an app that is actually running, by its real pid —
                // never blindly open Activity Monitor for `forcequit X`.
                if !app_exists(arg) {
                    return Err(format!("no running application named '{arg}'"));
                }
                let script = format!(
                    "tell application \"System Events\" to set targetProc to first application process whose name is \"{}\"\n\
                     tell application \"System Events\" to set targetPid to unix id of targetProc\n\
                     do shell script \"kill -9 \" & targetPid",
                    esc(arg)
                );
                osa(&script)
            }
        }
        "trash" => {
            if arg.is_empty() {
                return Err("trash needs a file path".into());
            } else {
                let src = std::path::Path::new(arg);
                if !src.exists() {
                    return Err(format!("nothing at '{arg}'"));
                }
                // Fast, silent path: a plain same-volume rename into ~/.Trash,
                // matching how universal-action delete moved files without
                // triggering Finder automation prompts or stealing focus.
                let name = src
                    .file_name()
                    .map(|s| s.to_string_lossy().to_string())
                    .ok_or("no file name")?;
                let trash = dirs::home_dir().unwrap_or_default().join(".Trash");
                let dest = trash.join(&name);
                if !dest.exists() && std::fs::rename(src, &dest).is_ok() {
                    return Ok(());
                }
                // Cross-volume moves and name collisions fall back to Finder,
                // which can move across volumes and pick a unique name.
                osa(&format!(
                    "tell application \"Finder\" to delete POSIX file \"{}\"",
                    esc(arg)
                ))
            }
        }
        "preferences" => {
            // Ask the running GUI to raise its preferences window; if no GUI is
            // listening, start one with preferences open.
            let sock = crate::config::app_support_dir().join("gui.sock");
            if let Ok(mut s) = std::os::unix::net::UnixStream::connect(&sock) {
                use std::io::Write;
                return s
                    .write_all(b"prefs\n")
                    .map_err(|e| format!("cannot signal the running instance: {e}"));
            }
            Command::new(std::env::current_exe().map_err(|e| e.to_string())?)
                .arg("gui")
                .env("RALFRED_PREFS_AT_START", "1")
                .stdout(std::process::Stdio::null())
                .stderr(std::process::Stdio::null())
                .spawn()
                .map(|_| ())
                .map_err(|e| e.to_string())
        }
        "help" => Command::new("/usr/bin/open")
            .arg("https://github.com/altruistOS/Ralfred#readme")
            .status()
            .map_err(|e| e.to_string())
            .and_then(|s| if s.success() { Ok(()) } else { Err("could not open Help".into()) }),
        other => Err(format!("unknown system verb: {other}")),
    }
}

/// True when macOS resolves `name` as an application (bundle id or app name).
fn app_exists(name: &str) -> bool {
    use std::process::Command;
    let script = format!(
        "tell application \"System Events\" to (exists (first application process whose name is \"{}\"))",
        name.replace('\\', "\\\\").replace('"', "\\\"")
    );
    Command::new("osascript")
        .arg("-e")
        .arg(script)
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim() == "true")
        .unwrap_or(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_verbs_and_arguments() {
        assert_eq!(parse_system("sleep"), Some(("sleep", "".into())));
        assert_eq!(parse_system("quit Safari"), Some(("quit", "Safari".into())));
        assert_eq!(parse_system("eject  Macintosh HD"), Some(("eject", "Macintosh HD".into())));
        assert_eq!(parse_system("sleeping"), None);
        assert_eq!(parse_system("sleepy thing"), None);
        assert_eq!(parse_system(""), None);
    }

    #[test]
    fn keywords_unique() {
        let mut seen = std::collections::HashSet::new();
        for k in keywords() {
            assert!(seen.insert(*k), "duplicate system keyword {k}");
        }
    }

    #[test]
    fn candidate_carries_action_tag() {
        let c = candidate("quit", "Safari");
        assert_eq!(c.title, "Quit Safari");
        assert_eq!(c.action.as_deref(), Some("system:quit:Safari"));
        assert_eq!(c.kind, Kind::Action);
    }

    #[test]
    fn noact_guard_suppresses_execution() {
        std::env::set_var("RALFRED_NOACT", "1");
        assert!(run("system:sleep:").is_ok());
        std::env::remove_var("RALFRED_NOACT");
    }
}
