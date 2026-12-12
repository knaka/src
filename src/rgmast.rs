//! Walk a Markdown document with the Go library go/gmast, linked in statically through its C interface, cmd-sandbox/cgmast, which go:rfront:run builds into .build/go/libgmast.a.
//!
//! Built only with the feature "gmast", which go:rfront:run turns on, so that `cargo build` does not need the Go library.

use std::ffi::{c_char, c_void, CStr, CString};
use std::marker::PhantomData;

use anyhow::{anyhow, Result};
use clap::Parser;

// The declarations of cmd-sandbox/cgmast, as in .build/go/libgmast.h.
#[link(name = "gmast", kind = "static")]
extern "C" {
    fn gmast_new(path: *const c_char, doc: *mut usize) -> *mut c_char;
    fn gmast_walk(
        doc: usize,
        cb: extern "C" fn(kind: *const c_char, data: *mut c_void),
        data: *mut c_void,
    ) -> *mut c_char;
    fn gmast_count(doc: usize) -> i64;
    fn gmast_free_doc(doc: usize);
    fn gmast_free_string(str: *mut c_char);
}

/// Take the error message that a function of the library returned, if any.
fn take_error(message: *mut c_char) -> Result<()> {
    if message.is_null() {
        return Ok(());
    }
    // SAFETY: A message from the library is a NUL-terminated string, released here only once.
    let text = unsafe { CStr::from_ptr(message) }
        .to_string_lossy()
        .into_owned();
    unsafe { gmast_free_string(message) };
    Err(anyhow!(text))
}

/// A Markdown document parsed by the library, held by its handle, which is released when the document is dropped.
struct Document {
    handle: usize,
    // Opts out of Send and Sync, which a bare usize would give without a word, so that they are given below only with the reason.
    _not_send_sync: PhantomData<*const ()>,
}

// SAFETY: The library may be called from any thread, as cgo allows, and its handles are safe for concurrent use. Nothing changes a document after gmast_new (go/gmast: New counts the nodes once, and Walk only reads), so it may also be used from several threads at once. Should go/gmast come to change a Document after New, these must go.
unsafe impl Send for Document {}
unsafe impl Sync for Document {}

impl Document {
    fn new(path: &str) -> Result<Self> {
        let path = CString::new(path)?;
        let mut handle = 0;
        take_error(unsafe { gmast_new(path.as_ptr(), &mut handle) })?;
        Ok(Self {
            handle,
            _not_send_sync: PhantomData,
        })
    }

    /// Call `f` with the kind of each node of the document, in document order.
    fn walk(&self, mut f: impl FnMut(&str)) -> Result<()> {
        // Called by the library for each node, with `data` pointing to `f`.
        extern "C" fn trampoline<F: FnMut(&str)>(kind: *const c_char, data: *mut c_void) {
            // SAFETY: `data` is the `&mut F` given below, alive during gmast_walk, and `kind` a NUL-terminated string valid during this call.
            let f = unsafe { &mut *data.cast::<F>() };
            let kind = unsafe { CStr::from_ptr(kind) }.to_string_lossy();
            f(&kind);
        }
        fn trampoline_of<F: FnMut(&str)>(
            _: &F,
        ) -> extern "C" fn(kind: *const c_char, data: *mut c_void) {
            trampoline::<F>
        }
        let cb = trampoline_of(&f);
        take_error(unsafe { gmast_walk(self.handle, cb, (&raw mut f).cast()) })
    }

    /// The number of nodes in the document, counted when it was parsed.
    fn count(&self) -> i64 {
        unsafe { gmast_count(self.handle) }
    }
}

impl Drop for Document {
    fn drop(&mut self) {
        unsafe { gmast_free_doc(self.handle) };
    }
}

/// Print the kind of each node of a Markdown document, parsed by the Go library go/gmast.
#[derive(Parser)]
struct Cmdline {
    /// The Markdown file to read
    #[arg(default_value = "go/gmast/testdata/test.md")]
    path: String,
}

fn main() -> Result<()> {
    let cmdline = Cmdline::parse();
    let doc = Document::new(&cmdline.path)?;
    doc.walk(|kind| println!("b87ac1b {kind}"))?;
    println!("380f0b5 {}", doc.count());
    Ok(())
}
