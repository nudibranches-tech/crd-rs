#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CRDS_DIR="$ROOT_DIR/crds/slinky"
CRDS_REL_DIR="crds/slinky"
CRATE_DIR="$ROOT_DIR/crates/slinky"
SRC_DIR="$CRATE_DIR/src"

if [ -z "${SLINKY_REF:-}" ]; then
    SLINKY_REF="$(gh release view --repo SlinkyProject/slurm-operator --json tagName -q '.tagName')"
    echo "==> Resolved latest Slinky slurm-operator release: $SLINKY_REF"
fi
REF="$SLINKY_REF"

BASE_URL="https://raw.githubusercontent.com/SlinkyProject/slurm-operator/${REF}/config/crd/bases"

mkdir -p "$CRDS_DIR" "$SRC_DIR"

echo "$REF" > "$CRDS_DIR/VERSION"
sed -i "s#^| \`crd-rs-slinky\` |.*#| \`crd-rs-slinky\` | [Slinky slurm-operator](https://github.com/SlinkyProject/slurm-operator) | \`${REF}\` |#" "$ROOT_DIR/README.md"

# CRD file -> module name mapping
declare -A CRDS=(
    ["slinky.slurm.net_accountings.yaml"]="accounting"
    ["slinky.slurm.net_controllers.yaml"]="controller"
    ["slinky.slurm.net_loginsets.yaml"]="login_set"
    ["slinky.slurm.net_nodesets.yaml"]="node_set"
    ["slinky.slurm.net_restapis.yaml"]="rest_api"
    ["slinky.slurm.net_tokens.yaml"]="token"
)

echo "==> Downloading Slinky slurm-operator CRDs (ref: $REF)..."

for crd_file in "${!CRDS[@]}"; do
    echo "  Downloading $crd_file..."
    curl -sSfL "${BASE_URL}/${crd_file}" -o "${CRDS_DIR}/${crd_file}"
done

echo "==> Generating Rust code with kopium..."

LIB_RS=""

for crd_file in "${!CRDS[@]}"; do
    mod_name="${CRDS[$crd_file]}"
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
name = "crd-rs-slinky"
version = "0.1.0"
edition = "2021"
license = "Apache-2.0"
repository = "https://github.com/nudibranches-tech/crd-rs"
description = "Kubernetes CRD bindings for Slinky slurm-operator"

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
cargo fmt -p crd-rs-slinky

echo "==> Running cargo check..."
K8S_OPENAPI_ENABLED_VERSION=1.32 cargo check -p crd-rs-slinky
echo "==> Slinky slurm-operator crate compiles successfully."
