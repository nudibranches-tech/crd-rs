#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CRDS_DIR="$ROOT_DIR/crds/kserve"
CRDS_REL_DIR="crds/kserve"
CRATE_DIR="$ROOT_DIR/crates/kserve"
SRC_DIR="$CRATE_DIR/src"

# Pinned to the version the Hyperfluid platform deploys; bump it together with
# the platform, or override with KSERVE_REF to try another release.
KSERVE_REF="${KSERVE_REF:-v0.21.0}"

mkdir -p "$CRDS_DIR" "$SRC_DIR"

echo "$KSERVE_REF" > "$CRDS_DIR/VERSION"
sed -i "s#^| \`crd-rs-kserve\` |.*#| \`crd-rs-kserve\` | [KServe](https://github.com/kserve/kserve) | \`$KSERVE_REF\` |#" "$ROOT_DIR/README.md"

BASE_URL="https://raw.githubusercontent.com/kserve/kserve/${KSERVE_REF}/config/crd/full"

# crd file|module name|api version (empty = the only/storage version)
# LLMInferenceService ships two served versions: v1alpha2 (storage) and
# v1alpha1. kopium generates one version per run, so each gets its own module.
CRDS=(
    "serving.kserve.io_inferenceservices.yaml|inference_service|"
    "serving.kserve.io_servingruntimes.yaml|serving_runtime|"
    "serving.kserve.io_clusterservingruntimes.yaml|cluster_serving_runtime|"
    "llmisvc/serving.kserve.io_llminferenceservices.yaml|llm_inference_service|v1alpha2"
    "llmisvc/serving.kserve.io_llminferenceservices.yaml|llm_inference_service_v1alpha1|v1alpha1"
)

declare -A DOWNLOADED=()
echo "==> Downloading KServe CRDs (ref: $KSERVE_REF)..."

for entry in "${CRDS[@]}"; do
    IFS='|' read -r crd_file _ <<< "$entry"
    [ "${DOWNLOADED[$crd_file]:-}" = 1 ] && continue
    echo "  Downloading $crd_file..."
    mkdir -p "$(dirname "${CRDS_DIR}/${crd_file}")"
    curl -sSfL "${BASE_URL}/${crd_file}" -o "${CRDS_DIR}/${crd_file}"
    DOWNLOADED[$crd_file]=1
done

echo "==> Generating Rust code with kopium..."

LIB_RS=""

for entry in "${CRDS[@]}"; do
    IFS='|' read -r crd_file mod_name api_version <<< "$entry"
    echo "  Generating module ${mod_name}..."
    version_args=()
    if [ -n "$api_version" ]; then
        version_args=(--api-version "$api_version")
    fi
    # Generate without prelude, then prepend the crate-level prelude import
    (cd "$ROOT_DIR" && kopium -f "${CRDS_REL_DIR}/${crd_file}" --schema=derived -d --hide-prelude "${version_args[@]}") > "${SRC_DIR}/${mod_name}.rs.tmp"
    {
        echo "use crate::prelude::*;"
        echo ""
        cat "${SRC_DIR}/${mod_name}.rs.tmp"
    } > "${SRC_DIR}/${mod_name}.rs"
    rm "${SRC_DIR}/${mod_name}.rs.tmp"
    LIB_RS="${LIB_RS}pub mod ${mod_name};\n"
done

# Write lib.rs with shared prelude and module declarations
cat > "${SRC_DIR}/lib.rs" <<'EOF'
#![allow(clippy::all)]

#[allow(unused_imports)]
mod prelude {
    pub use kube_derive::CustomResource;
    pub use schemars::JsonSchema;
    pub use serde::{Deserialize, Serialize};
    pub use std::collections::BTreeMap;
    pub use k8s_openapi::apimachinery::pkg::apis::meta::v1::Condition;
    pub use k8s_openapi::apimachinery::pkg::util::intstr::IntOrString;
}

EOF

echo -e "$LIB_RS" >> "${SRC_DIR}/lib.rs"

# Create Cargo.toml only if missing, so manual version bumps survive regeneration
if [ ! -f "${CRATE_DIR}/Cargo.toml" ]; then
    cat > "${CRATE_DIR}/Cargo.toml" <<'EOF'
[package]
name = "crd-rs-kserve"
version = "0.1.0"
edition = "2021"
license = "Apache-2.0"
repository = "https://github.com/nudibranches-tech/crd-rs"
description = "Kubernetes CRD bindings for KServe"

[dependencies]
k8s-openapi = { workspace = true, features = ["schemars"] }
kube = { workspace = true, default-features = false, features = [] }
kube-core = { workspace = true, features = ["schema"] }
kube-derive.workspace = true
schemars.workspace = true
serde.workspace = true
serde_json.workspace = true

[dev-dependencies]
k8s-openapi = { workspace = true, features = ["schemars"] }
kube = { workspace = true, features = ["client", "rustls-tls"] }

[package.metadata.docs.rs]
features = ["k8s-openapi/latest"]
EOF
fi

echo "==> Formatting..."
cd "$ROOT_DIR"
cargo fmt -p crd-rs-kserve

echo "==> Running cargo check..."
K8S_OPENAPI_ENABLED_VERSION=1.32 cargo check -p crd-rs-kserve
echo "==> KServe crate compiles successfully."
