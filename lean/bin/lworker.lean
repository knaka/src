import Lib.Greeting.Rpc
import Lib.Rpc.Server

/-!
lworker, the Lean worker, the counterpart of src/bin/rworker.rs.

Usage:

    lworker greet [<name>]          Greet the given name, World by default.
    lworker schema                  Print the OpenRPC document of the methods this worker exports.
    lworker rpc [--concurrency=<n>] Serve the methods as JSON-RPC 2.0 over stdin and stdout, framed with Content-Length headers, until stdin ends.
                                    Requests are handled concurrently, up to <n> at once, the number of CPUs by default, and responses may come in another order.
-/

open Lean Lib.Rpc Lib.Greeting

/-- The methods this worker exports over RPC. -/
def methods : List Method := [
  totalMethod "greet" "Greet the given name." greetValid
]

/-- The OpenRPC document of the methods this worker exports. -/
def document : Json := openrpcDocument "lworker" "0.1.0" methods

def usage : String :=
  "Usage: lworker greet [<name>] | lworker schema | lworker rpc [--concurrency=<n>]"

def main (args : List String) : IO UInt32 := do
  match args with
  | ["greet"] | ["greet", _] =>
    match ValidName.ofString? (args[1]?.getD "World") with
    | .ok name =>
      IO.println (greetValid { name }).message
      return 0
    | .error err =>
      IO.eprintln s!"Error: {err}"
      return 1
  | ["schema"] =>
    IO.println document.pretty
    return 0
  | "rpc" :: options =>
    -- 0 for the default, the number of CPUs.
    let mut concurrency := 0
    for option in options do
      match option.dropPrefix? "--concurrency=" with
      | some n =>
        let some n := n.copy.toNat?
          | IO.eprintln s!"Error: invalid concurrency: {n.copy}"; return 1
        concurrency := n
      | none =>
        IO.eprintln usage
        return 1
    if concurrency == 0 then
      -- The number of hardware threads, an internal API of the core, which tells 0 when it cannot.
      let cpus := (System.Platform.Internal.getHardwareConcurrency ()).toNat
      concurrency := if cpus == 0 then 4 else cpus
    try
      serve methods document concurrency
      return 0
    catch err =>
      IO.eprintln s!"Error: {err}"
      return 1
  | _ =>
    IO.eprintln usage
    return 1
