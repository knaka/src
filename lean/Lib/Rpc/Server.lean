import Lean.Data.Json
import Std.Sync.Mutex
import Lib.Rpc.JsonSchema

/-!
A small JSON-RPC 2.0 layer for workers, the counterpart of the Rust one in src/rpc.rs.

Methods are declared once with `method`, which gives both their handler and their OpenRPC description. `serve` serves them over stdin and stdout, with each message framed as in LSP: a `Content-Length` header, an empty line, and the JSON body of that many bytes. Requests are handled concurrently, and each response is written as soon as it is ready, so responses may come in another order than their requests. Stdout carries nothing but responses: log to stderr instead.
-/

open Lean

namespace Lib.Rpc

/-- The version of the OpenRPC specification the document follows. -/
def openrpcVersion : String := "1.3.2"

/-- The method that every worker answers with its OpenRPC document, as the OpenRPC specification defines it. -/
def discoverMethod : String := "rpc.discover"

/-- A JSON-RPC 2.0 error object. -/
structure RpcError where
  code : Int
  message : String
  data : Option Json := none

namespace RpcError

def parseErrorCode : Int := -32700
def invalidRequestCode : Int := -32600
def methodNotFoundCode : Int := -32601
def invalidParamsCode : Int := -32602
def internalErrorCode : Int := -32603

def parseError (detail : String) : RpcError := { code := parseErrorCode, message := "Parse error", data := some (.str detail) }
def invalidRequest (detail : String) : RpcError := { code := invalidRequestCode, message := "Invalid Request", data := some (.str detail) }
def methodNotFound (method : String) : RpcError := { code := methodNotFoundCode, message := "Method not found", data := some (.str method) }
def invalidParams (detail : String) : RpcError := { code := invalidParamsCode, message := "Invalid params", data := some (.str detail) }

def toJson (e : RpcError) : Json :=
  Json.mkObj ([("code", Lean.toJson e.code), ("message", .str e.message)] ++ (match e.data with
    | some data => [("data", data)]
    | none => []))

end RpcError

/-- An application-defined error a method can return, as the OpenRPC document lists it. -/
structure ErrorSpec where
  code : Int
  message : String

/-- The error type of a method, which lists the errors it can be turned into. -/
class RpcErrors (ε : Type) where
  specs : List ErrorSpec
  toRpcError : ε → RpcError

/-- The error type of a method that cannot fail. -/
instance : RpcErrors Empty where
  specs := []
  toRpcError err := nomatch err

/-- A method that a worker exports, with its description and its handler. -/
structure Method where
  name : String
  summary : String
  params : List FieldSchema
  result : Json
  /-- The named schemas that the params and the result refer to. -/
  defs : List (String × Json)
  errors : List ErrorSpec
  call : Json → Except RpcError Json

/-- The method `name`, which takes the fields of the structure `π` as its params by name, and returns `ρ` or fails with `ε`. Omitted params are taken as an empty object. -/
def method {π ρ ε : Type} [FromJson π] [JsonSchema π] [ToJson ρ] [JsonSchema ρ] [RpcErrors ε]
    (name summary : String) (handler : π → Except ε ρ) : Method where
  name := name
  summary := summary
  params := JsonSchema.fields π
  result := JsonSchema.schema ρ
  defs := (JsonSchema.fields π).flatMap (·.defs) ++ JsonSchema.defs ρ
  errors := RpcErrors.specs ε
  call params := do
    let params := match params with
      | .null => Json.mkObj []
      | params => params
    let params ← match fromJson? params with
      | .ok params => pure params
      | .error err => throw (RpcError.invalidParams err)
    match handler params with
    | .ok result => pure (toJson result)
    | .error err => throw (RpcErrors.toRpcError err)

/-- The method `name`, as `method`, whose handler cannot fail once the params have been read. -/
def totalMethod {π ρ : Type} [FromJson π] [JsonSchema π] [ToJson ρ] [JsonSchema ρ]
    (name summary : String) (handler : π → ρ) : Method :=
  method (ε := Empty) name summary fun params => .ok (handler params)

/-- The OpenRPC document of `methods`. -/
def openrpcDocument (title version : String) (methods : List Method) : Json := Id.run do
  let mut schemas : Array (String × Json) := #[]
  for m in methods do
    for (name, schema) in m.defs do
      unless schemas.any (·.1 == name) do
        schemas := schemas.push (name, schema)
  let methodJson (m : Method) : Json :=
    Json.mkObj (([
      ("name", .str m.name),
      ("paramStructure", "by-name"),
      ("params", Json.arr (m.params.toArray.map fun p => Json.mkObj (
        [("name", .str p.name)]
        ++ (match p.description with
          | some d => [("description", .str d)]
          | none => [])
        ++ [("required", .bool !p.optional), ("schema", p.schema)]))),
      ("result", Json.mkObj [("name", "result"), ("schema", m.result)])
    ] : List (String × Json))
    ++ (if m.summary.isEmpty then [] else [("summary", .str m.summary)])
    ++ (if m.errors.isEmpty then [] else
      [("errors", Json.arr (m.errors.toArray.map fun e => Json.mkObj [("code", toJson e.code), ("message", .str e.message)]))]))
  let document := [
    ("openrpc", .str openrpcVersion),
    ("info", Json.mkObj [("title", .str title), ("version", .str version)]),
    ("methods", Json.arr (methods.toArray.map methodJson))
  ]
  if schemas.isEmpty then
    return Json.mkObj document
  return Json.mkObj (document ++ [("components", Json.mkObj [("schemas", Json.mkObj schemas.toList)])])

/-! ## Handling requests -/

def errorResponse (id : Json) (err : RpcError) : Json :=
  Json.mkObj [("jsonrpc", "2.0"), ("id", id), ("error", err.toJson)]

/-- Handle a request and return the response, if any: notifications get none. -/
def handleRequest (methods : List Method) (document : Json) (request : Json) : Option Json := Id.run do
  let .obj fields := request
    | return some (errorResponse .null (RpcError.invalidRequest "a request must be an object"))
  -- A request without an id is a notification, which gets no response.
  let id? := fields.get? "id"
  let responseId ← match id? with
    | none => pure Json.null
    | some id@(.str _) | some id@(.num _) | some id@.null => pure id
    | some _ => return some (errorResponse .null (RpcError.invalidRequest "id must be a string, a number or null"))
  unless fields.get? "jsonrpc" == some (.str "2.0") do
    return some (errorResponse responseId (RpcError.invalidRequest "jsonrpc must be \"2.0\""))
  let some (.str methodName) := fields.get? "method"
    | return some (errorResponse responseId (RpcError.invalidRequest "method must be a string"))
  let params := (fields.get? "params").getD .null
  match params with
  | .obj _ | .arr _ | .null => pure ()
  | _ => return some (errorResponse responseId (RpcError.invalidRequest "params must be an object or an array"))
  let result : Except RpcError Json :=
    if methodName == discoverMethod then
      .ok document
    else
      match methods.find? (·.name == methodName) with
      | some m => m.call params
      | none => .error (RpcError.methodNotFound methodName)
  if id?.isNone then
    return none
  return some <| match result with
    | .ok result => Json.mkObj [("jsonrpc", "2.0"), ("id", responseId), ("result", result)]
    | .error err => errorResponse responseId err

/-- Handle a message, a single request or a batch of them, whose requests are handled in turn, as their responses go out together in one array. -/
def handleMessage (methods : List Method) (document : Json) : Json → Option Json
  | .arr requests =>
    if requests.isEmpty then
      some (errorResponse .null (RpcError.invalidRequest "empty batch"))
    else
      let responses := requests.filterMap (handleRequest methods document)
      if responses.isEmpty then none else some (.arr responses)
  | request => handleRequest methods document request

/-! ## Framing -/

/-- Read exactly `n` bytes, failing if the input ends before. -/
partial def readExactly (h : IO.FS.Stream) (n : Nat) : IO ByteArray := do
  let rec go (acc : ByteArray) : IO ByteArray := do
    if acc.size ≥ n then return acc
    let chunk ← h.read (n - acc.size).toUSize
    if chunk.isEmpty then
      throw <| IO.userError s!"the input ended in the body, short of the {n} bytes of its Content-Length"
    go (acc ++ chunk)
  go ByteArray.empty

/-- Read the body of the next message, or none if the input ends before it starts. -/
partial def readMessage (h : IO.FS.Stream) : IO (Option String) := do
  let rec headers (atStart : Bool) (length? : Option Nat) : IO (Option (Option Nat)) := do
    let line ← h.getLine
    if line.isEmpty then
      if atStart then return none
      throw <| IO.userError "the input ended in the headers"
    let header := (line.dropEndWhile (fun c => c == '\r' || c == '\n')).copy
    if header.isEmpty then
      return some length?
    let some colon := header.find? ':'
      | throw <| IO.userError s!"malformed header: {repr header}"
    let name := (header.sliceTo colon).copy.trimAscii.copy
    let value := (header.sliceFrom colon).copy.drop 1 |>.copy.trimAscii.copy
    -- Other headers, such as Content-Type, are ignored: the body is always JSON in UTF-8.
    if name.toLower == "content-length" then
      let some length := value.toNat?
        | throw <| IO.userError s!"invalid Content-Length: {repr value}"
      headers false (some length)
    else
      headers false length?
  let some length? ← headers true none
    | return none
  let some length := length?
    | throw <| IO.userError "no Content-Length header"
  let body ← readExactly h length
  match String.fromUTF8? body with
  | some body => return some body
  | none => return some ""

/-- Write a message with its header in one write, so that concurrent writers do not interleave. -/
def writeMessage (h : IO.FS.Stream) (message : Json) : IO Unit := do
  let body := message.compress
  h.putStr s!"Content-Length: {body.utf8ByteSize}\r\n\r\n{body}"
  h.flush

/-! ## Serving -/

/-- Serve `methods` over stdin and stdout until stdin ends, handling up to `concurrency` requests at once, each on a task of its own. `rpc.discover` is answered with `document`.

When `concurrency` requests are running, reading waits for one of them to finish, which holds the caller back through the pipe. When the input ends, or its framing breaks, the requests read so far are handled and their responses written before this returns or throws. -/
def serve (methods : List Method) (document : Json) (concurrency : Nat) : IO Unit := do
  let concurrency := max concurrency 1
  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  let writeLock ← Std.Mutex.new ()
  let respond (response : Json) : IO Unit :=
    writeLock.atomically (writeMessage stdout response)
  let running ← IO.mkRef (#[] : Array (Task (Except IO.Error Unit)))
  let waitAll : IO Unit := do
    for task in ← running.get do
      let _ ← IO.wait task
    running.set #[]
  try
    repeat
      let some body ← readMessage stdin
        | break
      match Json.parse body with
      | .error err => respond (errorResponse .null (RpcError.parseError err))
      | .ok message =>
        -- Forget the finished tasks, and wait for one to finish while there are as many running as allowed.
        let mut tasks ← (← running.get).filterM fun task => return !(← IO.hasFinished task)
        while tasks.size ≥ concurrency do
          if h : 0 < tasks.toList.length then
            let _ ← IO.waitAny tasks.toList h
          tasks ← tasks.filterM fun task => return !(← IO.hasFinished task)
        let task ← IO.asTask (prio := .dedicated) do
          if let some response := handleMessage methods document message then
            respond response
        running.set (tasks.push task)
  finally
    waitAll

end Lib.Rpc
