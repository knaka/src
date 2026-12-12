import Lake
open Lake DSL Lean Elab Command

package src

/--
Declare an executable for each `lean/bin/<name>.lean`, named `<name>`, so that putting a main there is enough to add a command.
Lake caches this configuration, so run `lake build -R` to reconfigure after adding a file.
-/
elab "lean_exes_in_lean_bin" : command => do
  let dir : System.FilePath := (← getFileName) |> System.FilePath.mk |>.parent |>.getD "." |>.join "lean" |>.join "bin"
  let entries ← liftIO dir.readDir
  for entry in entries.qsort (·.fileName < ·.fileName) do
    if entry.path.extension == some "lean" then
      let some name := entry.path.fileStem | continue
      -- Parse the declaration from text, as `lean_exe` quoted here would be hygienic and the target would not get the name written.
      let stx ← ofExcept <| Parser.runParserCategory (← getEnv) `command
        s!"@[default_target] lean_exe \"{name}\" where\n  srcDir := \"lean/bin\"\n  root := `«{name}»"
      elabCommand stx

/--
The Lean modules under lean/Lib/, which the executables can import, such as `import Lib.Greeting` for lean/Lib/Greeting.lean.
The common parent keeps the library apart from lean/bin/ and its module names apart from those of other packages.
-/
lean_lib Lib where
  srcDir := "lean"
  globs := #[.andSubmodules `Lib]

lean_exes_in_lean_bin

/--
The static library that go:lcaller:run builds from the C export of go/gmast, cmd-sandbox/gmastcabi/, which lgmastgen links in. As an input, so that Lake links the executable again when the library changes.
-/
input_file libgmastcabi where
  path := ".build/go/libgmastcabi.a"

/-- The C glue of the binding of go/gmast that crossbind-go generates, compiled with leanc, which finds the headers of Lean and of the C library that comes with it. -/
target lgmastgenGlue pkg : System.FilePath := do
  let srcJob ← inputTextFile <| pkg.dir / "lean" / "LGmastGen" / "Gmast.c"
  buildO (pkg.buildDir / "c" / "lgmastgen" / "Gmast.o") srcJob #[] #["-fPIC"] (← getLeanc)

/--
The binding of go/gmast in Lean that crossbind-go generates, as a library, as Lake finds the modules that an executable imports only in libraries.
In lean/, as lean/Lib/ is. A directory of its own, such as lean/lgmastgen/, would be found for the modules LGmastGen.* in lean/ before it on a file system that ignores case, and the language server would not find their sources.
-/
lean_lib LGmastGenBinding where
  srcDir := "lean"
  roots := #[`LGmastGen.Gmast]

/--
Walk a Markdown document with the Go library go/gmast through the C export and the binding of Lean that crossbind-go generates, as src/rgmastgen/ does from Rust. Not a default target, as it needs the Go library, which go:lcaller:run builds before it builds this.
-/
lean_exe lgmastgen where
  srcDir := "lean"
  root := `LGmastGen
  moreLinkObjs := #[lgmastgenGlue, libgmastcabi]
