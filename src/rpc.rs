//! A small JSON-RPC 2.0 layer for workers: each method is declared once with `rpc_method!`, in whichever file defines it, which registers both how to call it and its OpenRPC description, so that the code is the single source of truth of the calling convention.
//!
//! The registered methods are collected with `inventory`, so a worker that takes in the files of its methods, as with `automod::dir!`, gets a new method from a new file, with no list to edit.

use schemars::generate::SchemaSettings;
use schemars::{JsonSchema, SchemaGenerator};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

#[doc(hidden)]
pub use inventory;

mod client;
mod linked;
mod server;
pub use client::{Client, ClientError, Handler, Stream, ITEM_METHOD};
pub use linked::{CallFn, FreeFn, NotifyFn};
pub use server::{default_concurrency, serve, serve_concurrently, DISCOVER_METHOD};

/// The version of the OpenRPC specification the document follows.
pub const OPENRPC_VERSION: &str = "1.3.2";

/// Where the schemas of the types are put in the OpenRPC document, as a JSON pointer.
const SCHEMAS_PATH: &str = "/components/schemas";

/// A JSON-RPC 2.0 error object.
#[derive(Debug, Serialize, Deserialize)]
pub struct RpcError {
    pub code: i64,
    pub message: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub data: Option<Value>,
}

impl RpcError {
    pub const PARSE_ERROR: i64 = -32700;
    pub const INVALID_REQUEST: i64 = -32600;
    pub const METHOD_NOT_FOUND: i64 = -32601;
    pub const INVALID_PARAMS: i64 = -32602;
    pub const INTERNAL_ERROR: i64 = -32603;

    /// An error with `detail`, a string, as its data.
    fn with_detail(code: i64, message: &str, detail: impl ToString) -> Self {
        RpcError {
            code,
            message: message.to_string(),
            data: Some(Value::String(detail.to_string())),
        }
    }

    pub fn parse_error(detail: impl ToString) -> Self {
        Self::with_detail(Self::PARSE_ERROR, "Parse error", detail)
    }

    pub fn invalid_request(detail: impl ToString) -> Self {
        Self::with_detail(Self::INVALID_REQUEST, "Invalid Request", detail)
    }

    pub fn method_not_found(method: &str) -> Self {
        Self::with_detail(Self::METHOD_NOT_FOUND, "Method not found", method)
    }

    pub fn invalid_params(detail: impl ToString) -> Self {
        Self::with_detail(Self::INVALID_PARAMS, "Invalid params", detail)
    }

    pub fn internal_error(detail: impl ToString) -> Self {
        Self::with_detail(Self::INTERNAL_ERROR, "Internal error", detail)
    }
}

impl std::fmt::Display for RpcError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "JSON-RPC error {}: {}", self.code, self.message)?;
        if let Some(data) = &self.data {
            write!(f, ": {data}")?;
        }
        Ok(())
    }
}

impl std::error::Error for RpcError {}

/// An application-defined error a method can return, as the OpenRPC document lists it.
pub struct RpcErrorSpec {
    pub code: i64,
    pub message: &'static str,
}

/// The error type of a method, which lists the errors it can be turned into.
pub trait RpcErrors: Into<RpcError> {
    fn specs() -> Vec<RpcErrorSpec>;
}

/// The error type of a method that cannot fail.
impl RpcErrors for std::convert::Infallible {
    fn specs() -> Vec<RpcErrorSpec> {
        Vec::new()
    }
}

impl From<std::convert::Infallible> for RpcError {
    fn from(err: std::convert::Infallible) -> Self {
        match err {}
    }
}

/// Deserialize `params`, call `handler` with them and serialize its result. Omitted params are taken as an empty object.
pub fn call<P, R, E>(params: Value, handler: impl FnOnce(P) -> Result<R, E>) -> Result<Value, RpcError>
where
    P: DeserializeOwned,
    R: Serialize,
    E: Into<RpcError>,
{
    let params = if params.is_null() { Value::Object(Map::new()) } else { params };
    let params: P = serde_json::from_value(params).map_err(RpcError::invalid_params)?;
    let result = handler(params).map_err(Into::into)?;
    serde_json::to_value(result).map_err(RpcError::internal_error)
}

/// The description of one method, as `rpc_method!` registers it.
pub struct MethodDoc {
    name: &'static str,
    summary: String,
    /// A `$ref` to the schema of the params type, which must be a struct.
    params: Value,
    /// The schema of the result type.
    result: Value,
    errors: Vec<RpcErrorSpec>,
}

impl MethodDoc {
    pub fn new<P: JsonSchema, R: JsonSchema, E: RpcErrors>(
        generator: &mut SchemaGenerator,
        name: &'static str,
        doc: &[&str],
    ) -> Self {
        MethodDoc {
            name,
            summary: doc.iter().map(|line| line.trim()).collect::<Vec<_>>().join(" ").trim().to_string(),
            params: generator.subschema_for::<P>().to_value(),
            result: generator.subschema_for::<R>().to_value(),
            errors: E::specs(),
        }
    }
}

/// The name a `$ref` in the OpenRPC document points to, if it points to one of its schemas.
fn ref_name(schema: &Value) -> Option<String> {
    let reference = schema.get("$ref")?.as_str()?;
    let name = reference.strip_prefix(&format!("#{}/", SCHEMAS_PATH))?;
    Some(name.replace("~1", "/").replace("~0", "~"))
}

/// Turn the fields of the params struct into OpenRPC content descriptors, as JSON-RPC passes them by name.
fn content_descriptors(method: &str, params_def: &Value) -> Vec<Value> {
    if params_def.get("type").and_then(Value::as_str) != Some("object") {
        panic!("the params of {} must be a struct with named fields", method);
    }
    // A struct with no fields has no properties.
    let empty = Map::new();
    let properties = params_def.get("properties").and_then(Value::as_object).unwrap_or(&empty);
    let required: Vec<&str> = params_def
        .get("required")
        .and_then(Value::as_array)
        .map(|names| names.iter().filter_map(Value::as_str).collect())
        .unwrap_or_default();
    properties
        .iter()
        .map(|(name, schema)| {
            let mut schema = schema.clone();
            let mut descriptor = Map::new();
            descriptor.insert("name".to_string(), json!(name));
            if let Some(description) = schema.as_object_mut().and_then(|s| s.remove("description")) {
                descriptor.insert("description".to_string(), description);
            }
            descriptor.insert("required".to_string(), json!(required.contains(&name.as_str())));
            descriptor.insert("schema".to_string(), schema);
            Value::Object(descriptor)
        })
        .collect()
}

/// Build the OpenRPC document of the registered methods, in the order of their names.
pub fn openrpc_document(title: &str, version: &str) -> Value {
    // OpenRPC assumes JSON Schema draft-07.
    let mut generator = SchemaSettings::draft07()
        .with(|settings| settings.definitions_path = SCHEMAS_PATH.into())
        .into_generator();
    let docs: Vec<MethodDoc> = methods().iter().map(|method| (method.describe)(&mut generator)).collect();
    let mut schemas = generator.take_definitions(true);

    let mut params_defs = Vec::new();
    let methods: Vec<Value> = docs
        .iter()
        .map(|doc| {
            let params_name = ref_name(&doc.params)
                .unwrap_or_else(|| panic!("the params of {} must be a struct", doc.name));
            let params_def = schemas
                .get(&params_name)
                .unwrap_or_else(|| panic!("no schema for the params of {}", doc.name));
            let params = content_descriptors(doc.name, params_def);
            params_defs.push(params_name);
            let errors: Vec<Value> = doc
                .errors
                .iter()
                .map(|spec| json!({ "code": spec.code, "message": spec.message }))
                .collect();
            let mut method = json!({
                "name": doc.name,
                "paramStructure": "by-name",
                "params": params,
                "result": { "name": "result", "schema": doc.result },
            });
            if !doc.summary.is_empty() {
                method["summary"] = json!(doc.summary);
            }
            if !errors.is_empty() {
                method["errors"] = json!(errors);
            }
            method
        })
        .collect();

    // The params structs have been spread into content descriptors: drop their schemas unless something else refers to them.
    for name in params_defs {
        let Some(def) = schemas.remove(&name) else { continue };
        let reference = format!("\"#{}/{}\"", SCHEMAS_PATH, name.replace('~', "~0").replace('/', "~1"));
        let rest = format!("{}{}", Value::Array(methods.clone()), Value::Object(schemas.clone()));
        if rest.contains(&reference) {
            schemas.insert(name, def);
        }
    }

    let mut document = json!({
        "openrpc": OPENRPC_VERSION,
        "info": { "title": title, "version": version },
        "methods": methods,
    });
    if !schemas.is_empty() {
        document["components"] = json!({ "schemas": schemas });
    }
    document
}

/// A method that a worker exports, as `rpc_method!` registers it.
pub struct Method {
    pub name: &'static str,
    /// Call the method with its params.
    pub call: fn(Value) -> Result<Value, RpcError>,
    /// Describe the method, with the schemas of its types put in the generator.
    pub describe: fn(&mut SchemaGenerator) -> MethodDoc,
}

inventory::collect!(Method);

/// The registered methods, in the order of their names, which the registration does not keep. Panics if two have the same name.
pub fn methods() -> Vec<&'static Method> {
    let mut methods: Vec<&'static Method> = inventory::iter::<Method>.into_iter().collect();
    methods.sort_by_key(|method| method.name);
    if let Some(pair) = methods.windows(2).find(|pair| pair[0].name == pair[1].name) {
        panic!("the method {} is registered twice", pair[0].name);
    }
    methods
}

/// Call the registered method `method` with `params`.
pub fn dispatch(method: &str, params: Value) -> Result<Value, RpcError> {
    match inventory::iter::<Method>.into_iter().find(|m| m.name == method) {
        Some(m) => (m.call)(params),
        None => Err(RpcError::method_not_found(method)),
    }
}

/// Register a method that a worker exports, with its params, result and error types and its handler. Its doc comment becomes its summary in the OpenRPC document.
///
/// ```ignore
/// rpc_method! {
///     /// Greet the given name.
///     greet(GreetParams) -> GreetResult, GreetError = greet_checked;
/// }
/// ```
#[macro_export]
macro_rules! rpc_method {
    ($(#[doc = $doc:literal])* $name:ident ( $params:ty ) -> $result:ty , $error:ty = $handler:path ;) => {
        $crate::rpc::inventory::submit! {
            $crate::rpc::Method {
                name: stringify!($name),
                call: |params| $crate::rpc::call::<$params, $result, $error>(params, $handler),
                describe: |generator| $crate::rpc::MethodDoc::new::<$params, $result, $error>(generator, stringify!($name), &[$($doc),*]),
            }
        }
    };
}
