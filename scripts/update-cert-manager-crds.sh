#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CRDS_DIR="$ROOT_DIR/crds/cert-manager"
CRDS_REL_DIR="crds/cert-manager"
CRATE_DIR="$ROOT_DIR/crates/cert-manager"
SRC_DIR="$CRATE_DIR/src"

if [ -z "${CERT_MANAGER_REF:-}" ]; then
    CERT_MANAGER_REF="$(gh release view --repo cert-manager/cert-manager --json tagName -q '.tagName')"
    echo "==> Resolved latest cert-manager release: $CERT_MANAGER_REF"
fi
REF="$CERT_MANAGER_REF"

mkdir -p "$CRDS_DIR" "$SRC_DIR"

echo "$REF" > "$CRDS_DIR/VERSION"
sed -i "s#^| \`crd-rs-cert-manager\` |.*#| \`crd-rs-cert-manager\` | [cert-manager](https://github.com/cert-manager/cert-manager) | \`${REF}\` |#" "$ROOT_DIR/README.md"

# CRD file -> module name mapping
declare -A CRDS=(
    ["certificaterequests.cert-manager.io.yaml"]="certificate_request"
    ["certificates.cert-manager.io.yaml"]="certificate"
    ["clusterissuers.cert-manager.io.yaml"]="cluster_issuer"
    ["issuers.cert-manager.io.yaml"]="issuer"
    ["challenges.acme.cert-manager.io.yaml"]="challenge"
    ["orders.acme.cert-manager.io.yaml"]="order"
)

# cert-manager ships its CRDs as a single cert-manager.crds.yaml release asset. Split the bundle into one file per CRD.
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "==> Downloading cert-manager CRDs (ref: $REF)..."
curl -sSfL "https://github.com/cert-manager/cert-manager/releases/download/${REF}/cert-manager.crds.yaml" -o "$WORK_DIR/bundle.yaml"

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
name = "crd-rs-cert-manager"
version = "0.1.0"
edition = "2021"
license = "Apache-2.0"
repository = "https://github.com/nudibranches-tech/crd-rs"
description = "Kubernetes CRD bindings for cert-manager"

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
cargo fmt -p crd-rs-cert-manager

echo "==> Running cargo check..."
K8S_OPENAPI_ENABLED_VERSION=1.32 cargo check -p crd-rs-cert-manager
echo "==> cert-manager crate compiles successfully."
