use std::fmt;
use std::sync::LazyLock;

use regex::Regex;
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::rpc::{RpcError, RpcErrorSpec, RpcErrors};

/// Return a greeting to `name`.
pub fn greet(name: &str) -> String {
    format!("Hello, {}!", name)
}

/// The pattern a name must match as a whole.
pub const NAME_PATTERN: &str = "^[A-Z][a-z]+$";

static NAME_RE: LazyLock<Regex> = LazyLock::new(|| Regex::new(NAME_PATTERN).unwrap());

/// The parameters of greet.
#[derive(Debug, Deserialize, JsonSchema)]
#[serde(deny_unknown_fields)]
pub struct GreetParams {
    /// The name to greet: a capital letter followed by one or more lowercase letters.
    #[schemars(regex(pattern = NAME_PATTERN))]
    pub name: String,
}

/// The result of greet.
#[derive(Debug, Serialize, JsonSchema)]
pub struct GreetResult {
    /// The greeting.
    pub message: String,
}

/// The errors of greet.
#[derive(Debug)]
pub enum GreetError {
    /// The name does not match `NAME_PATTERN`.
    InvalidName(String),
}

impl GreetError {
    const INVALID_NAME_CODE: i64 = 1;
    const INVALID_NAME_MESSAGE: &str = "Not accepted as a name";
}

impl fmt::Display for GreetError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            GreetError::InvalidName(name) => write!(
                f,
                "{:?} is not accepted as a name: it must match /{}/",
                name, NAME_PATTERN
            ),
        }
    }
}

impl std::error::Error for GreetError {}

impl RpcErrors for GreetError {
    fn specs() -> Vec<RpcErrorSpec> {
        vec![RpcErrorSpec {
            code: Self::INVALID_NAME_CODE,
            message: Self::INVALID_NAME_MESSAGE,
        }]
    }
}

impl From<GreetError> for RpcError {
    fn from(err: GreetError) -> Self {
        match &err {
            GreetError::InvalidName(_) => RpcError {
                code: GreetError::INVALID_NAME_CODE,
                message: GreetError::INVALID_NAME_MESSAGE.to_string(),
                data: Some(serde_json::Value::String(err.to_string())),
            },
        }
    }
}

/// Return a greeting to `params.name`, which must match `NAME_PATTERN`.
pub fn greet_checked(params: GreetParams) -> Result<GreetResult, GreetError> {
    if !NAME_RE.is_match(&params.name) {
        return Err(GreetError::InvalidName(params.name));
    }
    Ok(GreetResult {
        message: greet(&params.name),
    })
}
