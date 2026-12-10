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

lean_exes_in_lean_bin
