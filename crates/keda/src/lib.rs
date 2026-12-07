#![allow(clippy::all)]

#[allow(unused_imports)]
mod prelude {
    pub use k8s_openapi::apimachinery::pkg::apis::meta::v1::Condition;
    pub use k8s_openapi::apimachinery::pkg::util::intstr::IntOrString;
    pub use kube_derive::CustomResource;
    pub use schemars::JsonSchema;
    pub use serde::{Deserialize, Serialize};
    pub use std::collections::BTreeMap;
}

pub mod cluster_trigger_authentication;
pub mod http_scaled_object;
pub mod interceptor_route;
pub mod scaled_job;
pub mod scaled_object;
pub mod trigger_authentication;
