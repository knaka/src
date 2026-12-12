//! rs-gfrontend greets each name given through gworker, the Go worker, which it runs as a child process and calls over JSON-RPC on its stdin and stdout. The calls of greet are made concurrently over the one connection; with --stream, a single call of greetEach streams the greetings back one by one.

use std::process::ExitCode;
use std::thread;

use clap::Parser;
use serde::{Deserialize, Serialize};
use src::rpc::{Client, ClientError, Stream};

// The types of the methods, as gworker's OpenRPC document (`gworker schema`) describes them. They are written by hand, as there is no generator of Rust clients yet.

/// The params of greet.
#[derive(Serialize)]
struct GreetParams<'a> {
    name: &'a str,
}

/// The params of greetEach.
#[derive(Serialize)]
struct GreetEachParams<'a> {
    names: &'a [String],
}

/// The result of greet, and each item of greetEach.
#[derive(Deserialize)]
struct GreetResult {
    message: String,
}

/// The code of the error that gworker returns for a name it does not accept.
const ERROR_INVALID_NAME: i64 = 1;

/// Greet each name through gworker, the Go worker.
#[derive(Parser)]
struct Cmdline {
    /// The gworker binary to run
    #[arg(long, default_value = "gworker")]
    worker: String,
    /// Greet all the names in a single call of greetEach, which streams the greetings back, and stop at the first name not accepted
    #[arg(long)]
    stream: bool,
    /// The names to greet
    #[arg(default_value = "World")]
    names: Vec<String>,
}

/// Print the detail of an error of a name not accepted, and tell whether it was one.
fn report_invalid_name(err: &ClientError) -> bool {
    match err {
        ClientError::Rpc(err) if err.code == ERROR_INVALID_NAME => {
            match err.data.as_ref().and_then(|data| data.as_str()) {
                Some(detail) => eprintln!("{detail}"),
                None => eprintln!("{}", err.message),
            }
            true
        }
        _ => false,
    }
}

fn greet_concurrently(client: &Client, names: &[String]) -> Result<bool, ClientError> {
    let results: Vec<Result<GreetResult, ClientError>> = thread::scope(|scope| {
        let calls: Vec<_> = names
            .iter()
            .map(|name| scope.spawn(move || client.call("greet", &GreetParams { name })))
            .collect();
        calls
            .into_iter()
            .map(|call| call.join().expect("a call panicked"))
            .collect()
    });
    let mut all_accepted = true;
    for result in results {
        match result {
            Ok(result) => println!("{}", result.message),
            Err(err) if report_invalid_name(&err) => all_accepted = false,
            Err(err) => return Err(err),
        }
    }
    Ok(all_accepted)
}

fn greet_streamed(client: &Client, names: &[String]) -> Result<bool, ClientError> {
    let stream: Stream<GreetResult> = client.call_stream("greetEach", &GreetEachParams { names });
    for item in stream {
        match item {
            Ok(result) => println!("{}", result.message),
            Err(err) if report_invalid_name(&err) => return Ok(false),
            Err(err) => return Err(err),
        }
    }
    Ok(true)
}

fn main() -> ExitCode {
    let cmdline = Cmdline::parse();
    let client = match Client::start(&cmdline.worker, &["rpc"]) {
        Ok(client) => client,
        Err(err) => {
            eprintln!("rs-gfrontend: running {}: {err}", cmdline.worker);
            return ExitCode::FAILURE;
        }
    };
    let greeted = if cmdline.stream {
        greet_streamed(&client, &cmdline.names)
    } else {
        greet_concurrently(&client, &cmdline.names)
    };
    let closed = client.close();
    match (greeted, closed) {
        (Err(err), _) => eprintln!("rs-gfrontend: {err}"),
        (_, Err(err)) => eprintln!("rs-gfrontend: {err}"),
        (Ok(false), _) => eprintln!("rs-gfrontend: some names were not accepted"),
        (Ok(true), Ok(())) => return ExitCode::SUCCESS,
    }
    ExitCode::FAILURE
}
