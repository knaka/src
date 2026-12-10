import Lib.Greeting

def main (args : List String) : IO Unit :=
  IO.println (Lib.Greeting.greet (args.headD "World"))
