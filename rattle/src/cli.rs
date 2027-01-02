//! Command-line parsing and generated help text.

use crate::model::{CliError, Config, Filter, Mode};
use crate::registry;

fn need_value<'a>(args: &'a [String], index: usize, option: &str) -> Result<&'a str, CliError> {
    if index + 1 >= args.len() {
        return Err(CliError::new(
            format!("Option {option} requires a non-empty value."),
            false,
        ));
    }
    let value = args[index + 1].as_str();
    if value.is_empty() || value.starts_with('-') {
        return Err(CliError::new(
            format!("Option {option} requires a non-empty value."),
            false,
        ));
    }
    Ok(value)
}

fn parse_names(value: &str) -> Vec<String> {
    let mut names = Vec::new();
    for name in value.split(',') {
        let cleaned = name.trim().to_ascii_lowercase();
        if !cleaned.is_empty() {
            names.push(cleaned);
        }
    }
    names
}

pub fn parse(args: &[String]) -> Result<Config, CliError> {
    let mut config = Config::default();
    let mut list = false;
    let mut dry_run = false;
    let mut self_update = false;
    let mut index = 0;

    while index < args.len() {
        let argument = args[index].as_str();
        match argument {
            "-h" | "--help" => {
                config.help = true;
                return Ok(config);
            }
            "-v" | "--version" => {
                config.version = true;
                return Ok(config);
            }
            "-l" | "--list" => list = true,
            "--self-update" => self_update = true,
            "-c" | "--check" => dry_run = true,
            "-C" | "--clean" | "--debloat" => config.filter = Filter::Clean,
            "--no-clean" | "--skip-clean" | "--skip-cleanup" => config.no_clean = true,
            "-S" | "--sudo" => config.force_preauth = true,
            "--no-sudo" => config.no_sudo = true,
            "--cli" => config.filter = Filter::Cli,
            "--desktop" => config.filter = Filter::Desktop,
            "--json" => config.json = true,
            "--force-git" => config.force_git = true,
            "-j" | "--jobs" => {
                let value = need_value(args, index, argument)?;
                match value.parse::<usize>() {
                    Ok(jobs) if jobs >= 1 && jobs <= 16 => config.jobs = jobs,
                    _ => {
                        return Err(CliError::new(
                            "aiup: --jobs requires an integer from 1 through 16.".to_string(),
                            false,
                        ));
                    }
                }
                index += 1;
            }
            "-o" | "--only" => {
                let value = need_value(args, index, argument)?;
                config.only.extend(parse_names(value));
                index += 1;
            }
            "-s" | "--skip" => {
                let value = need_value(args, index, argument)?;
                config.skip.extend(parse_names(value));
                index += 1;
            }
            "--no-color" => {}
            _ => {
                return Err(CliError::new(
                    format!("Unknown option: {argument}"),
                    true,
                ));
            }
        }
        index += 1;
    }

    if self_update {
        if dry_run
            || list
            || config.filter != Filter::All
            || !config.only.is_empty()
            || !config.skip.is_empty()
        {
            return Err(CliError::new(
                "aiup: --self-update cannot be combined with check, inventory, or target filters."
                    .to_string(),
                false,
            ));
        }
        config.mode = Mode::SelfUpdate;
        return Ok(config);
    }

    config.mode = if list {
        Mode::List
    } else if dry_run {
        Mode::Check
    } else if config.filter == Filter::Clean {
        Mode::Clean
    } else {
        Mode::Update
    };
    Ok(config)
}

pub fn usage(version: &str) -> String {
    let mut output = String::new();
    output.push_str("AIUP - Universal AI Harness & Desktop App Updater\n");
    output.push_str(&format!(
        "Version {version}  -  https://github.com/Nan0pk/AIup\n\n"
    ));
    output.push_str("USAGE:\n    aiup [OPTIONS]\n    uai  [OPTIONS]\n\n");
    output.push_str("OPTIONS:\n");
    output.push_str("    -h, --help       Show this documentation\n");
    output.push_str("    -v, --version    Show version number\n");
    output.push_str("    -l, --list       List detected apps and versions\n");
    output.push_str("    -c, --check      Target dry run; nothing is changed\n");
    output.push_str("    -C, --clean      Housekeeping and cache debloat only\n");
    output.push_str("    --self-update    Update AIup itself, then exit\n");
    output.push_str("    --no-clean       Skip the post-update debloat pass\n");
    output.push_str("    --cli            Only CLI harnesses and agent runtimes\n");
    output.push_str("    --desktop        Only desktop AI apps and workspaces\n");
    output.push_str("    -o, --only       Only these targets (comma-separated)\n");
    output.push_str("    -s, --skip       Skip these targets (comma-separated)\n");
    output.push_str("    -j, --jobs N     Updaters to run at once (1-16, default 4)\n");
    output.push_str("    -S, --sudo       Pre-authenticate sudo once\n");
    output.push_str("    --no-sudo        Never prompt for elevation\n");
    output.push_str("    --force-git      Stash, pull, and restore dirty checkouts\n");
    output.push_str("    --json           Machine-readable results\n");
    output.push_str("    --no-color       Disable coloured output\n\n");
    output.push_str("SUPPORTED TARGETS:\n");
    output.push_str(&format!("  CLI:      {}\n", registry::target_ids(crate::model::Scope::Cli)));
    output.push_str(&format!("  Desktop:  {}\n", registry::target_ids(crate::model::Scope::Desktop)));
    output.push_str(&format!("  Cleanup:  {}\n\n", registry::target_ids(crate::model::Scope::Clean)));
    output.push_str("EXAMPLES:\n");
    output.push_str("    aiup                 Update everything, then debloat\n");
    output.push_str("    aiup -l              Inventory of installed versions\n");
    output.push_str("    aiup -c              Dry run; nothing is changed\n");
    output.push_str("    aiup -C              Housekeeping only\n");
    output.push_str("    aiup -o claude,zcode Only these targets\n");
    output.push_str("    aiup -l --json       Inventory as JSON\n");
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(values: &[&str]) -> Vec<String> {
        values.iter().map(|value| (*value).to_string()).collect()
    }

    #[test]
    fn defaults_to_update_with_four_workers() {
        let config = parse(&args(&[])).unwrap();
        assert_eq!(config.mode, Mode::Update);
        assert_eq!(config.jobs, 4);
        assert!(!config.json);
        assert!(!config.no_clean);
    }

    #[test]
    fn selects_check_clean_and_inventory_modes() {
        assert_eq!(parse(&args(&["-c"])).unwrap().mode, Mode::Check);
        let clean = parse(&args(&["-C"])).unwrap();
        assert_eq!(clean.mode, Mode::Clean);
        assert_eq!(clean.filter, Filter::Clean);
        let inventory = parse(&args(&["--json", "-l"])).unwrap();
        assert_eq!(inventory.mode, Mode::List);
        assert!(inventory.json);
    }

    #[test]
    fn collects_filters_and_target_names() {
        let config = parse(&args(&["--cli", "-o", "AGY,Kilo", "-s", "goose"])).unwrap();
        assert_eq!(config.filter, Filter::Cli);
        assert_eq!(config.only, vec!["agy".to_string(), "kilo".to_string()]);
        assert_eq!(config.skip, vec!["goose".to_string()]);
    }

    #[test]
    fn rejects_unknown_options_and_bad_job_counts() {
        let unknown = parse(&args(&["--bogus"])).unwrap_err();
        assert!(unknown.show_usage);
        assert!(unknown.message.contains("--bogus"));
        assert!(parse(&args(&["--jobs", "99"])).is_err());
        assert!(parse(&args(&["--jobs"])).is_err());
    }

    #[test]
    fn self_update_rejects_incompatible_modes() {
        assert!(parse(&args(&["--self-update", "-c"])).is_err());
        assert_eq!(
            parse(&args(&["--self-update"])).unwrap().mode,
            Mode::SelfUpdate
        );
    }

    #[test]
    fn help_is_generated_from_the_registry() {
        let text = usage("1.3.4");
        assert!(text.contains("Version 1.3.4"));
        assert!(text.contains("claude"));
        assert!(text.contains("clean-dumps"));
    }
}
