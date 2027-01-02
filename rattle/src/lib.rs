//! Experimental Rattle port of AIup's pure decision-making core.
//!
//! This crate intentionally has no process, filesystem, network, or
//! self-update engine. See README.md for the current Rattle limitation and
//! for the boundary between this crate and the production Bash updater.

pub mod cli;
pub mod json;
pub mod model;
pub mod parsers;
pub mod plan;
pub mod registry;
pub mod report;
pub mod version;

pub const AIUP_VERSION: &str = "1.3.4";
