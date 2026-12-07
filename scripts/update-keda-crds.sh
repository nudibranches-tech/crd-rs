#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CRDS_DIR="$ROOT_DIR/crds/keda"
CRDS_REL_DIR="crds/keda"
CRATE_DIR="$ROOT_DIR/crates/keda"
SRC_DIR="$CRATE_DIR/src"

if [ -z "${KEDA_REF:-}" ]; then
    KEDA_REF="$(gh release view --repo kedacore/keda --json tagName -q '.tagName')"
    echo "==> Resolved latest KEDA release: $KEDA_REF"
fi
REF="$KEDA_REF"
if [ -z "${KEDA_HTTP_ADD_ON_REF:-}" ]; then
    KEDA_HTTP_ADD_ON_REF="$(gh release view --repo kedacore/http-add-on --json tagName -q '.tagName')"
    echo "==> Resolved latest http-add-on release: $KEDA_HTTP_ADD_ON_REF"
fi

BASE_URL="https://raw.githubusercontent.com/kedacore/keda/${REF}/config/crd/bases"
HTTP_ADD_ON_BASE_URL="https://raw.githubusercontent.com/kedacore/http-add-on/${KEDA_HTTP_ADD_ON_REF}/config/crd/bases"

mkdir -p "$CRDS_DIR" "$SRC_DIR"

echo "$REF" > "$CRDS_DIR/VERSION"
echo "$KEDA_HTTP_ADD_ON_REF" > "$CRDS_DIR/VERSION.http-add-on"
sed -i "s#^| \`crd-rs-keda\` |.*#| \`crd-rs-keda\` | [KEDA](https://github.com/kedacore/keda) | \`${REF}\` |#" "$ROOT_DIR/README.md"

# CRD file -> module name mapping
declare -A CRDS=(
    ["keda.sh_scaledobjects.yaml"]="scaled_object"
    ["keda.sh_scaledjobs.yaml"]="scaled_job"
    ["keda.sh_triggerauthentications.yaml"]="trigger_authentication"
    ["keda.sh_clustertriggerauthentications.yaml"]="cluster_trigger_authentication"
)
declare -A HTTP_ADD_ON_CRDS=(
    ["http.keda.sh_httpscaledobjects.yaml"]="http_scaled_object"
    ["http.keda.sh_interceptorroutes.yaml"]="interceptor_route"
)

echo "==> Downloading KEDA CRDs (ref: $REF)..."

for crd_file in "${!CRDS[@]}"; do
    echo "  Downloading $crd_file..."
    curl -sSfL "${BASE_URL}/${crd_file}" -o "${CRDS_DIR}/${crd_file}"
done
for crd_file in "${!HTTP_ADD_ON_CRDS[@]}"; do
    echo "  Downloading $crd_file..."
    curl -sSfL "${HTTP_ADD_ON_BASE_URL}/${crd_file}" -o "${CRDS_DIR}/${crd_file}"
done
declare -A ALL_CRDS=()
for k in "${!CRDS[@]}"; do ALL_CRDS["$k"]="${CRDS[$k]}"; done
for k in "${!HTTP_ADD_ON_CRDS[@]}"; do ALL_CRDS["$k"]="${HTTP_ADD_ON_CRDS[$k]}"; done

echo "==> Generating Rust code with kopium..."

LIB_RS=""

for crd_file in "${!ALL_CRDS[@]}"; do
    mod_name="${ALL_CRDS[$crd_file]}"
    echo "  Generating module ${mod_name}..."
    # Generate without prelude, then prepend the crate-level prelude import
    (cd "$ROOT_DIR" && kopium -f "${CRDS_REL_DIR}/${crd_file}" --schema=derived -d --hide-prelude) > "${SRC_DIR}/${mod_name}.rs.tmp"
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
name = "crd-rs-keda"
version = "0.1.0"
edition = "2021"
license = "Apache-2.0"
repository = "https://github.com/nudibranches-tech/crd-rs"
description = "Kubernetes CRD bindings for KEDA"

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
cargo fmt -p crd-rs-keda

echo "==> Running cargo check..."
K8S_OPENAPI_ENABLED_VERSION=1.32 cargo check -p crd-rs-keda
echo "==> KEDA crate compiles successfully."
