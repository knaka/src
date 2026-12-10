def main (args : List String) : IO Unit := do
  let name := args.headD "World"
  IO.println s!"Hello, {name}! (from Lean {Lean.versionString})"
