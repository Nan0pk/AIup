//! Pure target-selection and dry-run planning.

use crate::model::{Config, Mode, Scope, Target};

pub fn should_run(config: &Config, target: &Target) -> bool {
    if !config.filter.matches(target.scope) {
        return false;
    }
    if config.filter == crate::model::Filter::All
        && target.scope == Scope::Clean
        && config.no_clean
    {
        return false;
    }
    if config.skip.iter().any(|id| id.as_str() == target.id) {
        return false;
    }
    if !config.only.is_empty() {
        return config.only.iter().any(|id| id.as_str() == target.id);
    }
    true
}

pub fn selected(config: &Config, targets: &[Target]) -> Vec<Target> {
    let mut output = Vec::new();
    for target in targets {
        if should_run(config, target) {
            output.push((*target).clone());
        }
    }
    output
}

pub fn dry_run_skip(config: &Config, target: &Target) -> Option<String> {
    if config.mode == Mode::Check && !target.check_mode {
        Some(format!(
            "{} ships no non-mutating --check mode, so a dry run cannot verify it without changing your install",
            target.id
        ))
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::registry;

    #[test]
    fn filters_and_cleanup_flag_select_the_right_rows() {
        let mut config = Config::default();
        config.filter = crate::model::Filter::Cli;
        let selected_rows = selected(&config, registry::targets());
        assert!(selected_rows.iter().all(|target| target.scope == Scope::Cli));

        config.filter = crate::model::Filter::All;
        config.no_clean = true;
        assert!(selected(&config, registry::targets())
            .iter()
            .all(|target| target.scope != Scope::Clean));
    }

    #[test]
    fn only_and_skip_are_applied_in_registry_order() {
        let mut config = Config::default();
        config.only = vec!["kilo".to_string(), "agy".to_string()];
        let selected_rows = selected(&config, registry::targets());
        assert_eq!(selected_rows.len(), 2);
        assert_eq!(selected_rows[0].id, "agy");
        assert_eq!(selected_rows[1].id, "kilo");
        config.skip = vec!["agy".to_string()];
        assert_eq!(selected(&config, registry::targets())[0].id, "kilo");
    }

    #[test]
    fn dry_run_explains_uncheckable_targets() {
        let target = registry::find("goose").unwrap();
        let mut config = Config::default();
        assert!(dry_run_skip(&config, target).is_none());
        config.mode = Mode::Check;
        let reason = dry_run_skip(&config, target).unwrap();
        assert!(reason.contains("goose"));
        assert!(dry_run_skip(&config, registry::find("hermes").unwrap()).is_none());
    }
}
