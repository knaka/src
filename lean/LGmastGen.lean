import LGmastGen.Gmast

/-!
Walk a Markdown document with the Go library go/gmast, as src/rgmastgen/main.rs does from Rust, through the C export and the binding of Lean that crossbind-go generates: the C export cmd-sandbox/gmastcabi/, which go:lcaller:run builds into .build/go/libgmastcabi.a, and the binding LGmastGen/Gmast.lean, with its C glue LGmastGen/Gmast.c.

Built by go:lcaller:run, as it needs the Go library.
-/

/-- Print the kind of each node of a Markdown document, the file given or go/gmast/testdata/test.md, parsed by the Go library go/gmast, and then the number of the nodes. -/
def main (args : List String) : IO Unit := do
  let path := args.headD "go/gmast/testdata/test.md"
  let doc ← Gmast.new path
  doc.walk fun kind => IO.println s!"b87ac1b {kind}"
  IO.println s!"380f0b5 {← doc.count}"
