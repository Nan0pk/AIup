//! The single source of truth for AIup targets.
//!
//! Bash kept target metadata in several independent lists. Keeping it here
//! lets help, planning, inventory, and reports all derive from the same table.

use crate::model::{Scope, Target};

pub static TARGETS: &[Target] = &[
    Target { id: "agy", title: "Google Antigravity", scope: Scope::Cli, engine: "agy", check_mode: false, parallel_safe: true, owner: "" },
    Target { id: "claude", title: "Claude Code", scope: Scope::Cli, engine: "claude", check_mode: false, parallel_safe: true, owner: "" },
    Target { id: "codex", title: "OpenAI Codex", scope: Scope::Cli, engine: "codex", check_mode: false, parallel_safe: true, owner: "" },
    Target { id: "hermes", title: "Hermes Agent", scope: Scope::Cli, engine: "hermes", check_mode: true, parallel_safe: false, owner: "the install that owns the package files" },
    Target { id: "opencode", title: "OpenCode CLI", scope: Scope::Cli, engine: "opencode", check_mode: false, parallel_safe: false, owner: "" },
    Target { id: "mimo", title: "Xiaomi Mimocode", scope: Scope::Cli, engine: "mimo", check_mode: false, parallel_safe: true, owner: "" },
    Target { id: "kilo", title: "Kilo Agent", scope: Scope::Cli, engine: "kilo", check_mode: false, parallel_safe: true, owner: "" },
    Target { id: "goose", title: "Goose CLI", scope: Scope::Cli, engine: "goose", check_mode: false, parallel_safe: true, owner: "" },
    Target { id: "uv-tools", title: "Python uv Tools", scope: Scope::Cli, engine: "uv tool", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "pip-ai", title: "Python pip AI Tools", scope: Scope::Cli, engine: "pip (AI packages)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "npm-globals", title: "NPM AI Globals", scope: Scope::Cli, engine: "npm (global)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "ollama", title: "Ollama Runtime", scope: Scope::Cli, engine: "ollama", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "lms", title: "LM Studio CLI", scope: Scope::Cli, engine: "lms", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "chatgpt", title: "ChatGPT Desktop", scope: Scope::Desktop, engine: "App (RPM/DEB/MSIX/macOS)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "opencode-desktop", title: "OpenCode Desktop", scope: Scope::Desktop, engine: "App (RPM/DEB/AppImage/Win)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "aionui", title: "AionUi Workspace", scope: Scope::Desktop, engine: "Electron (app.asar/winget)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "antigravity-desktop", title: "Antigravity IDE", scope: Scope::Desktop, engine: "IDE (app.asar/pkg)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "zcode", title: "ZCode Desktop", scope: Scope::Desktop, engine: "Electron (ZCode/winget)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "copilot", title: "Microsoft Copilot", scope: Scope::Desktop, engine: "App / gh-copilot CLI", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "claude-desktop", title: "Claude Desktop", scope: Scope::Desktop, engine: "App (Anthropic.Claude)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "codex-desktop", title: "Codex Desktop", scope: Scope::Desktop, engine: "App (OpenAI.Codex)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "cowork-os", title: "CoWork-OS Desktop", scope: Scope::Desktop, engine: "Electron (~/CoWork-OS)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "orkas", title: "Orkas Desktop Client", scope: Scope::Desktop, engine: "Electron (~/Orkas)", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "hermes-desktop", title: "Hermes Desktop UI", scope: Scope::Desktop, engine: "UI (hermes/MSIX)", check_mode: true, parallel_safe: false, owner: "the Store package or the hermes source build" },
    Target { id: "clean-uv", title: "Python uv Cache", scope: Scope::Clean, engine: "uv cache prune", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "clean-npm", title: "NPM Cache & Logs", scope: Scope::Clean, engine: "npm cache verify", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "clean-pip", title: "Python Pip Cache", scope: Scope::Clean, engine: "pip cache purge", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "clean-installers", title: "Installer Packages", scope: Scope::Clean, engine: "cached installer files", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "clean-git", title: "Git Housekeeping", scope: Scope::Clean, engine: "git gc --auto", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "clean-electron", title: "Electron Archives", scope: Scope::Clean, engine: "electron cache", check_mode: true, parallel_safe: false, owner: "" },
    Target { id: "clean-dnf", title: "DNF / APT Cache", scope: Scope::Clean, engine: "dnf clean / apt autoclean", check_mode: true, parallel_safe: false, owner: "an active sudo session" },
    Target { id: "clean-dumps", title: "Crash Dumps", scope: Scope::Clean, engine: "Crashpad dumps", check_mode: true, parallel_safe: false, owner: "" },
];

pub fn targets() -> &'static [Target] {
    TARGETS
}

pub fn find(id: &str) -> Option<&'static Target> {
    for target in TARGETS {
        if target.id == id {
            return Some(target);
        }
    }
    None
}

pub fn target_ids(scope: Scope) -> String {
    let mut names = Vec::new();
    for target in TARGETS {
        if target.scope == scope {
            names.push(target.id);
        }
    }
    names.join(", ")
}

pub fn inventory_key(id: &str) -> String {
    match id {
        "uv-tools" => "uv_tools".to_string(),
        "pip-ai" => "pip_ai".to_string(),
        "npm-globals" => "npm_globals".to_string(),
        "opencode-desktop" => "opencode_desktop".to_string(),
        "antigravity-desktop" => "antigravity_desktop".to_string(),
        "claude-desktop" => "claude_desktop".to_string(),
        "codex-desktop" => "codex_desktop".to_string(),
        "cowork-os" => "cowork_os".to_string(),
        "hermes-desktop" => "hermes_desktop".to_string(),
        _ => id.to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn registry_has_unique_ids_and_all_scopes() {
        assert!(TARGETS.len() >= 30);
        for (index, target) in TARGETS.iter().enumerate() {
            assert!(find(target.id).is_some());
            for other in TARGETS.iter().skip(index + 1) {
                assert!(target.id != other.id);
            }
        }
        assert!(target_ids(Scope::Cli).contains("claude"));
        assert!(target_ids(Scope::Desktop).contains("zcode"));
        assert!(target_ids(Scope::Clean).contains("clean-uv"));
    }

    #[test]
    fn inventory_keys_match_the_bash_schema() {
        assert_eq!(inventory_key("uv-tools"), "uv_tools");
        assert_eq!(inventory_key("cowork-os"), "cowork_os");
        assert_eq!(inventory_key("hermes-desktop"), "hermes_desktop");
        assert_eq!(inventory_key("agy"), "agy");
    }
}
