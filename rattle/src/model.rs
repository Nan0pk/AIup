//! Shared, typed values for the experimental Rattle port.
//!
//! The production updater is deliberately not imported here. These types make
//! the pure decision-making code independent of files, processes, and the
//! host operating system.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scope {
    Cli,
    Desktop,
    Clean,
}

impl Scope {
    pub fn label(self) -> &'static str {
        match self {
            Scope::Cli => "CLI",
            Scope::Desktop => "DESKTOP",
            Scope::Clean => "CLEAN",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Update,
    Check,
    Clean,
    List,
    SelfUpdate,
}

impl Mode {
    pub fn label(self) -> &'static str {
        match self {
            Mode::Update => "update",
            Mode::Check => "check",
            Mode::Clean => "clean",
            Mode::List => "list",
            Mode::SelfUpdate => "self-update",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Filter {
    All,
    Cli,
    Desktop,
    Clean,
}

impl Filter {
    pub fn matches(self, scope: Scope) -> bool {
        match self {
            Filter::All => true,
            Filter::Cli => scope == Scope::Cli,
            Filter::Desktop => scope == Scope::Desktop,
            Filter::Clean => scope == Scope::Clean,
        }
    }
}

/// One row in the target registry. The registry owns static strings, so a
/// target can be inspected without allocating or cloning a vector.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Target {
    pub id: &'static str,
    pub title: &'static str,
    pub scope: Scope,
    pub engine: &'static str,
    pub check_mode: bool,
    pub parallel_safe: bool,
    pub owner: &'static str,
}

/// Parsed command-line configuration.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Config {
    pub mode: Mode,
    pub filter: Filter,
    pub only: Vec<String>,
    pub skip: Vec<String>,
    pub jobs: usize,
    pub json: bool,
    pub no_clean: bool,
    pub force_git: bool,
    pub no_sudo: bool,
    pub force_preauth: bool,
    pub help: bool,
    pub version: bool,
}

impl Default for Config {
    fn default() -> Self {
        Config {
            mode: Mode::Update,
            filter: Filter::All,
            only: Vec::new(),
            skip: Vec::new(),
            jobs: 4,
            json: false,
            no_clean: false,
            force_git: false,
            no_sudo: false,
            force_preauth: false,
            help: false,
            version: false,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CliError {
    pub message: String,
    pub show_usage: bool,
}

impl CliError {
    pub fn new(message: String, show_usage: bool) -> Self {
        CliError { message, show_usage }
    }
}
