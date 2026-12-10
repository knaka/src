import Lake
open Lake DSL Lean Elab Command

package src

/--
Declare an executable for each `lean-bin/<name>.lean`, named `<name>`, so that putting a main there is enough to add a command.
Lake caches this configuration, so run `lake build -R` to reconfigure after adding a file.
-/
elab "lean_exes_in_lean_bin" : command => do
  let dir : System.FilePath := (← getFileName) |> System.FilePath.mk |>.parent |>.getD "." |>.join "lean-bin"
  let entries ← liftIO dir.readDir
  for entry in entries.qsort (·.fileName < ·.fileName) do
    if entry.path.extension == some "lean" then
      let some name := entry.path.fileStem | continue
      -- Parse the declaration from text, as `lean_exe` quoted here would be hygienic and the target would not get the name written.
      let stx ← ofExcept <| Parser.runParserCategory (← getEnv) `command
        s!"@[default_target] lean_exe \"{name}\" where\n  srcDir := \"lean-bin\"\n  root := `«{name}»"
      elabCommand stx

/--
The Lean modules under lib/Lib/, which the executables can import, such as `import Lib.Greeting` for lib/Lib/Greeting.lean.
lib/ holds libraries in other languages too; the common parent keeps Lake out of them and the module names apart from those of other packages.
-/
lean_lib Lib where
  srcDir := "lib"
  globs := #[.andSubmodules `Lib]

lean_exes_in_lean_bin
