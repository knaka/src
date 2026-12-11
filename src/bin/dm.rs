use std::env::set_var;
use std::fs::File;
use std::io::{self, BufReader, IsTerminal, Read, Write};

use anyhow::{Context, Result};
use clap::Parser;

const BYTES_PER_LINE: usize = 16;
const CH_NOT_PRINTABLE: char = '.';

const ESC_SEQ_RED: &str = "\x1b[31m";
const ESC_SEQ_RESET: &str = "\x1b[0m";

/// The width of the hexadecimal column: two digits for each byte, with a space between.
const HEXES_WIDTH: usize = BYTES_PER_LINE * 3 - 1;

fn dump_file(input_stream: impl Read, writer: &mut dyn Write, colored: bool) -> Result<()> {
    let mut reader = BufReader::new(input_stream);
    let mut line = Vec::with_capacity(BYTES_PER_LINE);
    let not_printable = if colored {
        format!("{ESC_SEQ_RED}{CH_NOT_PRINTABLE}{ESC_SEQ_RESET}")
    } else {
        CH_NOT_PRINTABLE.to_string()
    };
    for addr in (0..).step_by(BYTES_PER_LINE) {
        line.clear();
        // Read up to a full line, as a single read() may return fewer bytes before the end, such as from a pipe.
        reader
            .by_ref()
            .take(BYTES_PER_LINE as u64)
            .read_to_end(&mut line)?;
        if line.is_empty() {
            break;
        }
        let hexes = line
            .iter()
            .map(|byte| format!("{byte:02X}"))
            .collect::<Vec<_>>()
            .join(" ");
        let asciis = line
            .iter()
            .map(|&byte| {
                if byte.is_ascii_graphic() {
                    char::from(byte).to_string()
                } else {
                    not_printable.clone()
                }
            })
            .collect::<String>();
        // Padded apart, as the width in a format would count the characters of the escape sequences, which take no room on the screen.
        let padding = " ".repeat(BYTES_PER_LINE - line.len());
        writeln!(
            writer,
            "{addr:08X} | {hexes:<HEXES_WIDTH$} | {asciis}{padding}"
        )?;
    }
    Ok(())
}

const STDIN_FILENAME: &str = "-";

/// What `dm_entry` reads, writes and how, given by `main`, or by the tests.
struct DmParams<'a> {
    stdin: &'a mut dyn Read,
    stdout: &'a mut dyn Write,
    /// Whether to color the bytes that are not printable, as when stdout is a terminal.
    colored: bool,
    _verbose: bool,
    files: Vec<String>,
}

/// The entry point, which dumps each file, or stdin for "-" or for no file at all.
fn dm_entry(params: DmParams) -> Result<()> {
    let stdin_only = [STDIN_FILENAME.to_string()];
    let files: &[String] = if params.files.is_empty() {
        &stdin_only
    } else {
        &params.files
    };
    for file in files {
        // Declared out here, without a value, so that the file outlives the branch that opens it.
        let mut opened_file;
        let input: &mut dyn Read = if file == STDIN_FILENAME {
            &mut *params.stdin
        } else {
            opened_file = File::open(file).context("8493036")?;
            &mut opened_file
        };
        dump_file(input, params.stdout, params.colored)?;
    }
    Ok(())
}

#[derive(Parser)]
struct Cmdline {
    #[arg(short, long)]
    verbose: bool,
    files: Vec<String>,
}

fn main() -> Result<()> {
    let cmdline = Cmdline::parse();
    if cmdline.verbose {
        // Make "anyhow" capture a backtrace in each error, which it decides by this variable when it first creates one, so it must be set before any error. Setting it is unsafe, as another thread reading the environment at the same time could see it broken; there is only this thread yet.
        unsafe { set_var("RUST_BACKTRACE", "full") };
    }
    match dm_entry(DmParams {
        stdin: &mut io::stdin().lock(),
        stdout: &mut io::stdout().lock(),
        colored: io::stdout().is_terminal(),
        _verbose: cmdline.verbose,
        files: cmdline.files,
    }) {
        // Rust ignores SIGPIPE, so a reader that goes away, such as head(1), shows up as this error rather than ending the process. Take it as the end of the output, as a command killed by the signal would.
        Err(err)
            if err
                .downcast_ref::<io::Error>()
                .is_some_and(|err| err.kind() == io::ErrorKind::BrokenPipe) =>
        {
            Ok(())
        }
        result => result,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dump(mut stdin: &[u8], colored: bool, files: &[&str]) -> Result<String> {
        let mut stdout = Vec::new();
        dm_entry(DmParams {
            stdin: &mut stdin,
            stdout: &mut stdout,
            colored,
            files: files.iter().map(ToString::to_string).collect(),
            _verbose: true,
        })?;
        Ok(String::from_utf8(stdout)?)
    }

    #[test]
    fn dumps_stdin_without_files() {
        assert_eq!(
            dump(b"hello\n\tworld", false, &[]).unwrap(),
            "00000000 | 68 65 6C 6C 6F 0A 09 77 6F 72 6C 64             | hello..world    \n",
        );
    }

    #[test]
    fn breaks_lines_every_16_bytes() {
        assert_eq!(
            dump(b"0123456789abcdefg", false, &["-"]).unwrap(),
            concat!(
                "00000000 | 30 31 32 33 34 35 36 37 38 39 61 62 63 64 65 66 | 0123456789abcdef\n",
                "00000010 | 67                                              | g               \n",
            ),
        );
    }

    /// A reader that gives one byte at each read(), as a slow pipe may.
    struct Trickle<'a>(&'a [u8]);

    impl Read for Trickle<'_> {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            let Some((&first, rest)) = self.0.split_first() else {
                return Ok(0);
            };
            if buf.is_empty() {
                return Ok(0);
            }
            buf[0] = first;
            self.0 = rest;
            Ok(1)
        }
    }

    #[test]
    fn fills_lines_from_short_reads() {
        let mut stdout = Vec::new();
        dump_file(Trickle(b"0123456789abcdefg"), &mut stdout, false).unwrap();
        assert_eq!(
            String::from_utf8(stdout).unwrap(),
            concat!(
                "00000000 | 30 31 32 33 34 35 36 37 38 39 61 62 63 64 65 66 | 0123456789abcdef\n",
                "00000010 | 67                                              | g               \n",
            ),
        );
    }

    #[test]
    fn colors_unprintable_bytes() {
        assert_eq!(
            dump(b"a\0", true, &[]).unwrap(),
            "00000000 | 61 00                                           | a\x1b[31m.\x1b[0m              \n",
        );
    }

    #[test]
    fn dumps_files_in_order() {
        let path = std::env::temp_dir().join(format!("dm-test-{}", std::process::id()));
        std::fs::write(&path, b"file").unwrap();
        let path_str = path.to_str().unwrap();
        let result = dump(b"in", false, &[path_str, "-"]);
        std::fs::remove_file(&path).unwrap();
        assert_eq!(
            result.unwrap(),
            concat!(
                "00000000 | 66 69 6C 65                                     | file            \n",
                "00000000 | 69 6E                                           | in              \n",
            ),
        );
    }

    #[test]
    fn fails_on_missing_file() {
        let err = dump(b"", false, &["/nonexistent/dm-test"]).unwrap_err();
        assert!(err.downcast_ref::<io::Error>().is_some());
    }
}
