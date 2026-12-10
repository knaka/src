def main (args : List String) : IO Unit :=
  IO.println s!"Hello, {args.headD "World"}!"
