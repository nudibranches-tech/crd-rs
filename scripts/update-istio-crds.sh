#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CRDS_DIR="$ROOT_DIR/crds/istio"
CRDS_REL_DIR="crds/istio"
CRATE_DIR="$ROOT_DIR/crates/istio"
SRC_DIR="$CRATE_DIR/src"

if [ -z "${ISTIO_REF:-}" ]; then
    ISTIO_REF="$(gh release view --repo istio/istio --json tagName -q '.tagName')"
    echo "==> Resolved latest Istio release: $ISTIO_REF"
fi
REF="$ISTIO_REF"

mkdir -p "$CRDS_DIR" "$SRC_DIR"

echo "$REF" > "$CRDS_DIR/VERSION"
sed -i "s#^| \`crd-rs-istio\` |.*#| \`crd-rs-istio\` | [Istio](https://github.com/istio/istio) | \`${REF}\` |#" "$ROOT_DIR/README.md"

# CRD file -> module name mapping
declare -A CRDS=(
    ["authorizationpolicies.security.istio.io.yaml"]="authorization_policy"
    ["peerauthentications.security.istio.io.yaml"]="peer_authentication"
    ["requestauthentications.security.istio.io.yaml"]="request_authentication"
    ["destinationrules.networking.istio.io.yaml"]="destination_rule"
    ["gateways.networking.istio.io.yaml"]="gateway"
    ["serviceentries.networking.istio.io.yaml"]="service_entry"
    ["sidecars.networking.istio.io.yaml"]="sidecar"
    ["virtualservices.networking.istio.io.yaml"]="virtual_service"
    ["workloadentries.networking.istio.io.yaml"]="workload_entry"
    ["workloadgroups.networking.istio.io.yaml"]="workload_group"
    ["envoyfilters.networking.istio.io.yaml"]="envoy_filter"
    ["proxyconfigs.networking.istio.io.yaml"]="proxy_config"
    ["telemetries.telemetry.istio.io.yaml"]="telemetry"
    ["wasmplugins.extensions.istio.io.yaml"]="wasm_plugin"
)

# Istio ships all its CRDs in a single crd-all.gen.yaml. Split the bundle into one file per CRD.
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "==> Downloading Istio CRDs (ref: $REF)..."
curl -sSfL "https://raw.githubusercontent.com/istio/istio/${REF}/manifests/charts/base/files/crd-all.gen.yaml" -o "$WORK_DIR/bundle.yaml"

awk -v out="$WORK_DIR" '
function flush() {
    if (doc != "" && is_crd && name != "") {
        gsub(/"/, "", name)
        printf "%s", doc > (out "/" name ".yaml")
        close(out "/" name ".yaml")
    }
    doc = ""; name = ""; is_crd = 0
}
/^---[ \t]*$/ { flush(); next }
{
    doc = doc $0 "\n"
    if ($0 ~ /^kind: CustomResourceDefinition[ \t]*$/) is_crd = 1
    if (name == "" && $0 ~ /^  name: /) { name = $2 }
}
END { flush() }
' "$WORK_DIR/bundle.yaml"

for crd_file in "${!CRDS[@]}"; do
    if [ ! -f "$WORK_DIR/${crd_file}" ]; then
        echo "ERROR: ${crd_file} not found in the upstream bundle" >&2
        exit 1
    fi
    cp "$WORK_DIR/${crd_file}" "${CRDS_DIR}/${crd_file}"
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
name = "crd-rs-istio"
version = "0.1.0"
edition = "2021"
license = "Apache-2.0"
repository = "https://github.com/nudibranches-tech/crd-rs"
description = "Kubernetes CRD bindings for Istio"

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
cargo fmt -p crd-rs-istio

echo "==> Running cargo check..."
K8S_OPENAPI_ENABLED_VERSION=1.32 cargo check -p crd-rs-istio
echo "==> Istio crate compiles successfully."
