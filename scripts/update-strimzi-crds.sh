#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CRDS_DIR="$ROOT_DIR/crds/strimzi"
CRDS_REL_DIR="crds/strimzi"
CRATE_DIR="$ROOT_DIR/crates/strimzi"
SRC_DIR="$CRATE_DIR/src"

# Pinned to the version the Hyperfluid platform deploys; bump it together with
# the platform, or override with STRIMZI_REF to try another release.
STRIMZI_REF="${STRIMZI_REF:-1.3.1}"

mkdir -p "$CRDS_DIR" "$SRC_DIR"

echo "$STRIMZI_REF" > "$CRDS_DIR/VERSION"
sed -i "s#^| \`crd-rs-strimzi\` |.*#| \`crd-rs-strimzi\` | [Strimzi](https://github.com/strimzi/strimzi-kafka-operator) | \`$STRIMZI_REF\` |#" "$ROOT_DIR/README.md"

BASE_URL="https://raw.githubusercontent.com/strimzi/strimzi-kafka-operator/${STRIMZI_REF}/install/cluster-operator"

# crd file|module name|api version (all Strimzi 1.x CRDs ship only kafka.strimzi.io/v1)
CRDS=(
    "040-Crd-kafka.yaml|kafka|"
    "041-Crd-kafkaconnect.yaml|kafka_connect|"
    "043-Crd-kafkatopic.yaml|kafka_topic|"
    "045-Crd-kafkanodepool.yaml|kafka_node_pool|"
    "047-Crd-kafkaconnector.yaml|kafka_connector|"
)

declare -A DOWNLOADED=()
echo "==> Downloading Strimzi CRDs (ref: $STRIMZI_REF)..."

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
name = "crd-rs-strimzi"
version = "0.1.0"
edition = "2021"
license = "Apache-2.0"
repository = "https://github.com/nudibranches-tech/crd-rs"
description = "Kubernetes CRD bindings for Strimzi Kafka operator"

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
cargo fmt -p crd-rs-strimzi

echo "==> Running cargo check..."
K8S_OPENAPI_ENABLED_VERSION=1.32 cargo check -p crd-rs-strimzi
echo "==> Strimzi crate compiles successfully."
