//! Typed run results and text/JSON renderers.
//!
//! Status and scope remain enums until the final rendering step. This avoids
//! the Bash implementation's parallel string arrays and makes an unknown
//! status a compile-time error rather than a silent empty report field.

use crate::json;
use crate::model::{Mode, Scope};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Status {
    UpToDate,
    Updated,
    Available,
    Cleaned,
    Cached,
    Skipped,
    Dirty,
    Failed,
}

impl Status {
    pub fn label(self) -> &'static str {
        match self {
            Status::UpToDate => "UP TO DATE",
            Status::Updated => "UPDATED",
            Status::Available => "UPDATE AVAIL",
            Status::Cleaned => "CLEANED",
            Status::Cached => "CACHED",
            Status::Skipped => "SKIPPED",
            Status::Dirty => "DIRTY (SKIPPED)",
            Status::Failed => "FAILED",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ResultRow {
    pub target: String,
    pub scope: Scope,
    pub status: Status,
    pub details: String,
    pub duration: String,
    pub reason: Option<String>,
}

impl ResultRow {
    pub fn new(
        target: &str,
        scope: Scope,
        status: Status,
        details: &str,
        duration: &str,
    ) -> Self {
        ResultRow {
            target: target.to_string(),
            scope,
            status,
            details: details.to_string(),
            duration: duration.to_string(),
            reason: None,
        }
    }

    pub fn with_reason(mut self, reason: &str) -> Self {
        self.reason = if reason.is_empty() {
            None
        } else {
            Some(reason.to_string())
        };
        self
    }
}

fn reason_text(row: &ResultRow) -> Option<&str> {
    match &row.reason {
        Some(reason) if !reason.is_empty() => Some(reason.as_str()),
        _ => None,
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Counts {
    pub total: usize,
    pub up_to_date: usize,
    pub updated: usize,
    pub cleaned: usize,
    pub cached: usize,
    pub available: usize,
    pub skipped: usize,
    pub failed: usize,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Summary {
    pub version: String,
    pub os: String,
    pub arch: String,
    pub pkg_manager: String,
    pub mode: Mode,
    pub counts: Counts,
    pub results: Vec<ResultRow>,
}

pub fn count(rows: &[ResultRow]) -> Counts {
    let mut counts = Counts::default();
    counts.total = rows.len();
    for row in rows {
        match row.status {
            Status::UpToDate => counts.up_to_date += 1,
            Status::Updated => counts.updated += 1,
            Status::Cleaned => counts.cleaned += 1,
            Status::Cached => counts.cached += 1,
            Status::Available => counts.available += 1,
            Status::Skipped | Status::Dirty => counts.skipped += 1,
            Status::Failed => counts.failed += 1,
        }
    }
    counts
}

fn looks_like_version(text: &str) -> bool {
    let trimmed = text.trim();
    let bare = if let Some(rest) = trimmed.strip_prefix('v') {
        rest
    } else if let Some(rest) = trimmed.strip_prefix('V') {
        rest
    } else {
        trimmed
    };
    let mut has_digit = false;
    for character in bare.chars() {
        if character.is_ascii_digit() {
            has_digit = true;
        } else if character != '.' {
            return false;
        }
    }
    has_digit
}

pub fn summary_outcome(status: Status, detail: &str) -> String {
    match status {
        Status::Updated => {
            if looks_like_version(detail) {
                format!("Updated to {detail}")
            } else {
                "Update completed".to_string()
            }
        }
        Status::UpToDate => {
            if looks_like_version(detail) {
                format!("Current: {detail}")
            } else if detail.to_ascii_lowercase().contains("current") {
                detail.to_string()
            } else {
                "No change needed".to_string()
            }
        }
        Status::Available => {
            if looks_like_version(detail) {
                format!("Available: {detail}")
            } else {
                "Update available".to_string()
            }
        }
        Status::Failed => "See diagnostic below".to_string(),
        Status::Skipped | Status::Dirty => "See skip note below".to_string(),
        Status::Cached => "Cached package ready".to_string(),
        Status::Cleaned => {
            if detail.is_empty() {
                "Cleanup complete".to_string()
            } else {
                detail.to_string()
            }
        }
    }
}

fn pad_right(value: &str, width: usize) -> String {
    let mut output = value.to_string();
    let mut length = value.chars().count();
    while length < width {
        output.push(' ');
        length += 1;
    }
    output
}

pub fn render_dashboard(summary: &Summary) -> String {
    let mut output = String::new();
    output.push_str("AIUP Sync Summary Dashboard\n");
    output.push_str("+---------------------+------------+-----------------+----------------------+-------+\n");
    output.push_str("| Target              | Scope      | Status          | Outcome              | Time  |\n");
    output.push_str("+---------------------+------------+-----------------+----------------------+-------+\n");
    for row in &summary.results {
        let outcome = summary_outcome(row.status, &row.details);
        output.push_str(&format!(
            "| {} | {} | {} | {} | {} |\n",
            pad_right(&row.target, 19),
            pad_right(row.scope.label(), 10),
            pad_right(row.status.label(), 15),
            pad_right(&outcome, 20),
            pad_right(&row.duration, 5)
        ));
    }
    output.push_str("+---------------------+------------+-----------------+----------------------+-------+\n");
    output.push_str(&format!(
        "  Total: {} items  |  {} up-to-date  |  {} updated",
        summary.counts.total, summary.counts.up_to_date, summary.counts.updated
    ));
    if summary.counts.cleaned > 0 {
        output.push_str(&format!("  |  {} cleaned", summary.counts.cleaned));
    }
    if summary.counts.cached > 0 {
        output.push_str(&format!("  |  {} cached", summary.counts.cached));
    }
    if summary.counts.available > 0 {
        output.push_str(&format!("  |  {} available", summary.counts.available));
    }
    if summary.counts.skipped > 0 {
        output.push_str(&format!("  |  {} skipped", summary.counts.skipped));
    }
    if summary.counts.failed > 0 {
        output.push_str(&format!("  |  {} failed", summary.counts.failed));
    }
    output.push('\n');
    output
}

pub fn render_skip_reasons(summary: &Summary) -> String {
    if summary.counts.skipped == 0 {
        return String::new();
    }
    let mut output = "Skipped - why, and what to do\n".to_string();
    for row in &summary.results {
        if row.status != Status::Skipped && row.status != Status::Dirty {
            continue;
        }
        let reason = reason_text(row).unwrap_or("No reason recorded");
        output.push_str(&format!("  - {} ({})\n", row.target, row.scope.label()));
        output.push_str(&format!("      Why:  {reason}\n"));
        let distinct_detail = match reason_text(row) {
            Some(reason) => row.details.as_str() != reason,
            None => !row.details.is_empty(),
        };
        if !row.details.is_empty() && distinct_detail {
            output.push_str(&format!("      Next: {}\n", row.details));
        }
    }
    output
}

pub fn render_failure_reasons(summary: &Summary) -> String {
    if summary.counts.failed == 0 {
        return String::new();
    }
    let mut output = "Failed - why, and how to investigate\n".to_string();
    for row in &summary.results {
        if row.status != Status::Failed {
            continue;
        }
        let reason = match reason_text(row) {
            Some(reason) => reason,
            None if !row.details.is_empty() => row.details.as_str(),
            None => "No diagnostic was recorded.",
        };
        output.push_str(&format!(
            "  - {} ({}) - {}\n",
            row.target,
            row.scope.label(),
            row.details
        ));
        output.push_str(&format!("      Why:  {reason}\n"));
        output.push_str(&format!(
            "      Next: Retry only this target with aiup -o {}.\n",
            row.target
        ));
    }
    output
}

fn push_count(output: &mut String, name: &str, value: usize, comma: bool) {
    output.push_str(&format!("    \"{name}\": {value}"));
    if comma {
        output.push(',');
    }
    output.push('\n');
}

/// Render the same schema as `emit_json_report`, without jq or Python.
/// `reason` is present only when a row actually has one.
pub fn render_json(summary: &Summary) -> String {
    let mut output = String::new();
    output.push_str("{\n  \"version\": ");
    json::push_string(&mut output, &summary.version);
    output.push_str(",\n  \"os\": ");
    json::push_string(&mut output, &summary.os);
    output.push_str(",\n  \"arch\": ");
    json::push_string(&mut output, &summary.arch);
    output.push_str(",\n  \"pkg_manager\": ");
    json::push_string(&mut output, &summary.pkg_manager);
    output.push_str(",\n  \"mode\": ");
    json::push_string(&mut output, summary.mode.label());
    output.push_str(",\n  \"counts\": {\n");
    push_count(&mut output, "total", summary.counts.total, true);
    push_count(&mut output, "up_to_date", summary.counts.up_to_date, true);
    push_count(&mut output, "updated", summary.counts.updated, true);
    push_count(&mut output, "cleaned", summary.counts.cleaned, true);
    push_count(&mut output, "cached", summary.counts.cached, true);
    push_count(&mut output, "available", summary.counts.available, true);
    push_count(&mut output, "skipped", summary.counts.skipped, true);
    push_count(&mut output, "failed", summary.counts.failed, false);
    output.push_str("  },\n  \"results\": [");

    if summary.results.is_empty() {
        output.push_str("]\n}\n");
        return output;
    }
    output.push('\n');
    let last = summary.results.len() - 1;
    for (index, row) in summary.results.iter().enumerate() {
        output.push_str("    {\n      \"target\": ");
        json::push_string(&mut output, &row.target);
        output.push_str(",\n      \"scope\": ");
        json::push_string(&mut output, row.scope.label());
        output.push_str(",\n      \"status\": ");
        json::push_string(&mut output, row.status.label());
        output.push_str(",\n      \"details\": ");
        json::push_string(&mut output, &row.details);
        output.push_str(",\n      \"duration\": ");
        json::push_string(&mut output, &row.duration);
        match reason_text(row) {
            Some(reason) => {
                output.push_str(",\n      \"reason\": ");
                json::push_string(&mut output, reason);
                output.push('\n');
            }
            None => output.push('\n'),
        }
        output.push_str("    }");
        if index != last {
            output.push(',');
        }
        output.push('\n');
    }
    output.push_str("  ]\n}\n");
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    fn summary(rows: Vec<ResultRow>) -> Summary {
        let counts = count(&rows);
        Summary {
            version: "1.3.4".to_string(),
            os: "Linux".to_string(),
            arch: "x86_64".to_string(),
            pkg_manager: "dnf".to_string(),
            mode: Mode::Update,
            counts,
            results: rows,
        }
    }

    #[test]
    fn outcomes_are_derived_from_typed_status() {
        assert_eq!(summary_outcome(Status::Updated, "1.2.3"), "Updated to 1.2.3");
        assert_eq!(summary_outcome(Status::Updated, "Upgraded tools"), "Update completed");
        assert_eq!(summary_outcome(Status::UpToDate, "v2.0.0"), "Current: v2.0.0");
        assert_eq!(summary_outcome(Status::Available, "3.1.0"), "Available: 3.1.0");
        assert_eq!(summary_outcome(Status::Failed, "whatever"), "See diagnostic below");
        assert_eq!(summary_outcome(Status::Cleaned, ""), "Cleanup complete");
    }

    #[test]
    fn counts_tally_every_status_family() {
        let rows = vec![
            ResultRow::new("agy", Scope::Cli, Status::Updated, "1.0.0", "1.0s"),
            ResultRow::new("claude", Scope::Cli, Status::UpToDate, "2.0.0", "0.5s"),
            ResultRow::new("hermes", Scope::Cli, Status::Skipped, "Store", "0.1s"),
            ResultRow::new("uv-tools", Scope::Cli, Status::Available, "1.0", "0.2s"),
            ResultRow::new("opencode", Scope::Cli, Status::Failed, "boom", "3.0s"),
        ];
        let counts = count(&rows);
        assert_eq!(counts.total, 5);
        assert_eq!(counts.updated, 1);
        assert_eq!(counts.up_to_date, 1);
        assert_eq!(counts.skipped, 1);
        assert_eq!(counts.available, 1);
        assert_eq!(counts.failed, 1);
    }

    #[test]
    fn dashboard_and_reason_sections_include_diagnostics() {
        let rows = vec![
            ResultRow::new("hermes", Scope::Cli, Status::Skipped, "Store (MSIX)", "0.1s")
                .with_reason("the Store owns this package"),
            ResultRow::new("opencode", Scope::Cli, Status::Failed, "boom", "3.0s")
                .with_reason("exit code 1"),
        ];
        let report = summary(rows);
        let dashboard = render_dashboard(&report);
        assert!(dashboard.contains("AIUP Sync Summary Dashboard"));
        assert!(dashboard.contains("hermes"));
        assert!(dashboard.contains("1 failed"));
        let skips = render_skip_reasons(&report);
        assert!(skips.contains("the Store owns this package"));
        let failures = render_failure_reasons(&report);
        assert!(failures.contains("exit code 1"));
        assert!(failures.contains("aiup -o opencode"));

        let dirty = summary(vec![ResultRow::new(
            "cowork-os",
            Scope::Desktop,
            Status::Dirty,
            "dirty checkout",
            "0.1s",
        )]);
        assert!(render_skip_reasons(&dirty).contains("dirty checkout"));
    }

    #[test]
    fn json_omits_healthy_reasons_and_escapes_diagnostics() {
        let empty_reason = ResultRow::new("agy", Scope::Cli, Status::Updated, "1.0.0", "1.0s")
            .with_reason("");
        assert!(empty_reason.reason.is_none());
        let rows = vec![
            ResultRow::new("agy", Scope::Cli, Status::Updated, "1.0.0", "1.0s"),
            ResultRow::new("hermes", Scope::Cli, Status::Skipped, "a\"b\n", "0.1s")
                .with_reason("Store \\ owner"),
        ];
        let rendered = render_json(&summary(rows));
        assert!(rendered.contains("\"version\": \"1.3.4\""));
        assert!(rendered.contains("\"target\": \"agy\""));
        assert!(rendered.contains("a\\\"b\\n"));
        assert!(rendered.contains("Store \\\\ owner"));
        assert_eq!(rendered.matches("\"reason\"").count(), 1);
        assert!(render_json(&summary(Vec::new())).contains("\"results\": []"));
    }
}
