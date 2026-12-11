//! A small JSON-RPC 2.0 layer for workers: methods are declared once with `rpc_methods!`, which generates both a dispatcher and their OpenRPC description, so that the code is the single source of truth of the calling convention.

use schemars::generate::SchemaSettings;
use schemars::{JsonSchema, SchemaGenerator};
use serde::de::DeserializeOwned;
use serde::Serialize;
use serde_json::{json, Map, Value};

mod server;
pub use server::{default_concurrency, serve, serve_concurrently, DISCOVER_METHOD};

/// The version of the OpenRPC specification the document follows.
pub const OPENRPC_VERSION: &str = "1.3.2";

/// Where the schemas of the types are put in the OpenRPC document, as a JSON pointer.
const SCHEMAS_PATH: &str = "/components/schemas";

/// A JSON-RPC 2.0 error object.
#[derive(Debug, Serialize)]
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

/// An application-defined error a method can return, as the OpenRPC document lists it.
pub struct RpcErrorSpec {
    pub code: i64,
    pub message: &'static str,
}

/// The error type of a method, which lists the errors it can be turned into.
pub trait RpcErrors: Into<RpcError> {
    fn specs() -> Vec<RpcErrorSpec>;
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

/// The description of one method, as `rpc_methods!` collects it.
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
    let properties = params_def
        .get("properties")
        .and_then(Value::as_object)
        .unwrap_or_else(|| panic!("the params of {} must be a struct with named fields", method));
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

/// Build the OpenRPC document of the methods that `methods` collects with the generator it is given.
pub fn openrpc_document(
    title: &str,
    version: &str,
    methods: impl FnOnce(&mut SchemaGenerator) -> Vec<MethodDoc>,
) -> Value {
    // OpenRPC assumes JSON Schema draft-07.
    let mut generator = SchemaSettings::draft07()
        .with(|settings| settings.definitions_path = SCHEMAS_PATH.into())
        .into_generator();
    let docs = methods(&mut generator);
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

/// Declare the methods a worker exports, and generate `dispatch`, which calls one by name, and `openrpc_methods`, which describes them for `openrpc_document`.
///
/// ```ignore
/// rpc_methods! {
///     /// Greet the given name.
///     greet(GreetParams) -> GreetResult, GreetError = greet_checked;
/// }
/// ```
#[macro_export]
macro_rules! rpc_methods {
    ($( $(#[doc = $doc:literal])* $name:ident ( $params:ty ) -> $result:ty , $error:ty = $handler:path ; )*) => {
        /// Call the method `method` with `params`.
        pub fn dispatch(method: &str, params: ::serde_json::Value) -> ::std::result::Result<::serde_json::Value, $crate::rpc::RpcError> {
            match method {
                $( stringify!($name) => $crate::rpc::call::<$params, $result, $error>(params, $handler), )*
                _ => Err($crate::rpc::RpcError::method_not_found(method)),
            }
        }

        /// Describe the methods for `openrpc_document`.
        pub fn openrpc_methods(generator: &mut ::schemars::SchemaGenerator) -> ::std::vec::Vec<$crate::rpc::MethodDoc> {
            vec![ $( $crate::rpc::MethodDoc::new::<$params, $result, $error>(generator, stringify!($name), &[$($doc),*]), )* ]
        }
    };
}
