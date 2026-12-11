use clap::{Parser, Subcommand};
use regex::Regex;

use src::greeting::greet;

#[derive(Parser)]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Greet the given name
    Greet {
        /// The name to greet
        #[arg(default_value = "World")]
        name: String,
    },
}

/// The pattern a name must match as a whole.
const NAME_PATTERN: &str = "^[A-Z][a-z]+$";

fn main() {
    match Cli::parse().command {
        Commands::Greet { name } => {
            let name_re = Regex::new(NAME_PATTERN).unwrap();
            if !name_re.is_match(&name) {
                eprintln!("Error: {:?} is not accepted as a name: it must match /{}/", name, NAME_PATTERN);
                std::process::exit(1);
            }
            println!("{}", greet(&name));
        }
    }
}
