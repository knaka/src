//! Walk a Markdown document with the Go library go/gmast, as src/rgmast.rs does, but through the C export and the binding that crossbind-go generates instead of ones written by hand: the C export cmd-sandbox/gmastcabi/, which go:rfront:gen:run builds into .build/go/libgmastcabi.a, and the binding gmast_gen.rs.
//!
//! Built only with the feature "gmastgen", which go:rfront:gen:run turns on, so that `cargo build` does not need the Go library.

use anyhow::Result;
use clap::Parser;

mod gmast_gen;

/// Print the kind of each node of a Markdown document, parsed by the Go library go/gmast.
#[derive(Parser)]
struct Cmdline {
    /// The Markdown file to read
    #[arg(default_value = "go/gmast/testdata/test.md")]
    path: String,
}

fn main() -> Result<()> {
    let cmdline = Cmdline::parse();
    let doc = gmast_gen::new(&cmdline.path)?;
    doc.walk(|kind| println!("b87ac1b {kind}"))?;
    println!("380f0b5 {}", doc.count());
    Ok(())
}
