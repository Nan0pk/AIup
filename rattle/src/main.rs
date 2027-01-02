//! Experimental entry point for the Rattle core preview.
//!
//! Operational modes fail closed: this crate cannot start the processes that
//! AIup needs to inspect or update applications. The production entry point
//! remains `bin/aiup`.

use aiup_core::{cli, AIUP_VERSION};

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let config = match cli::parse(&args) {
        Ok(config) => config,
        Err(error) => {
            eprintln!("{}", error.message);
            if error.show_usage {
                eprintln!("{}", cli::usage(AIUP_VERSION));
            }
            std::process::exit(2);
        }
    };

    if config.help {
        println!("{}", cli::usage(AIUP_VERSION));
        return;
    }
    if config.version {
        println!("aiup version {} (Rattle experimental core)", AIUP_VERSION);
        return;
    }

    eprintln!("aiup-rattle: operational modes are unavailable in this pure-core preview.");
    eprintln!(
        "Rattle's current standard library cannot start processes; use bin/aiup for updates, inventory, and cleanup."
    );
    std::process::exit(3);
}
