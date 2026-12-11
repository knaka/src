use clap::{Parser, Subcommand};

use src::greeting::{greet_checked, GreetError, GreetParams, GreetResult};
use src::rpc::openrpc_document;
use src::rpc_methods;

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
    /// Print the OpenRPC document of the methods this worker exports
    Schema,
}

/// The methods this worker exports over RPC.
mod methods {
    use super::*;

    rpc_methods! {
        /// Greet the given name.
        greet(GreetParams) -> GreetResult, GreetError = greet_checked;
    }
}

fn main() {
    match Cli::parse().command {
        Commands::Greet { name } => match greet_checked(GreetParams { name }) {
            Ok(result) => println!("{}", result.message),
            Err(err) => {
                eprintln!("Error: {}", err);
                std::process::exit(1);
            }
        },
        Commands::Schema => {
            let document = openrpc_document(
                env!("CARGO_BIN_NAME"),
                env!("CARGO_PKG_VERSION"),
                methods::openrpc_methods,
            );
            println!("{}", serde_json::to_string_pretty(&document).unwrap());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::methods::dispatch;
    use serde_json::json;

    #[test]
    fn dispatch_greet() {
        assert_eq!(
            dispatch("greet", json!({ "name": "Alice" })).unwrap(),
            json!({ "message": "Hello, Alice!" })
        );
    }

    #[test]
    fn dispatch_errors() {
        assert_eq!(dispatch("greet", json!({ "name": "alice" })).unwrap_err().code, 1);
        assert_eq!(dispatch("greet", json!({})).unwrap_err().code, -32602);
        assert_eq!(dispatch("greet", json!({ "name": "Alice", "x": 1 })).unwrap_err().code, -32602);
        assert_eq!(dispatch("nope", json!({})).unwrap_err().code, -32601);
    }
}
