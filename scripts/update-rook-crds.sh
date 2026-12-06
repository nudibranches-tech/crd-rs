#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CRDS_DIR="$ROOT_DIR/crds/rook"
CRDS_REL_DIR="crds/rook"
CRATE_DIR="$ROOT_DIR/crates/rook"
SRC_DIR="$CRATE_DIR/src"

# Pinned to the version the Hyperfluid platform deploys; bump it together with
# the platform, or override with ROOK_REF to try another release.
ROOK_REF="${ROOK_REF:-v1.21.3}"

mkdir -p "$CRDS_DIR" "$SRC_DIR"

echo "$ROOK_REF" > "$CRDS_DIR/VERSION"
sed -i "s#^| \`crd-rs-rook\` |.*#| \`crd-rs-rook\` | [Rook](https://github.com/rook/rook) | \`$ROOK_REF\` |#" "$ROOT_DIR/README.md"

BASE_URL="https://raw.githubusercontent.com/rook/rook/${ROOK_REF}/deploy/examples"

# Rook ships every CRD in one multi-document file (deploy/examples/crds.yaml).
# It is split into one file per CRD (named after metadata.name) so kopium can
# read each of them.
# crd file|module name|api version (all ceph.rook.io/v1)
CRDS=(
    "cephclusters.ceph.rook.io.yaml|ceph_cluster|"
    "cephblockpools.ceph.rook.io.yaml|ceph_block_pool|"
    "cephfilesystems.ceph.rook.io.yaml|ceph_filesystem|"
    "cephobjectstores.ceph.rook.io.yaml|ceph_object_store|"
    "cephobjectstoreusers.ceph.rook.io.yaml|ceph_object_store_user|"
)

echo "==> Downloading Rook CRDs (ref: $ROOK_REF)..."

ALL_CRDS="$(mktemp)"
trap 'rm -f "$ALL_CRDS"' EXIT
curl -sSfL "${BASE_URL}/crds.yaml" -o "$ALL_CRDS"

# Drop the previous split so a CRD removed upstream does not linger
rm -f "$CRDS_DIR"/*.yaml
awk -v out="$CRDS_DIR" '
    function flush() {
        if (name != "" && buf != "") { f = out "/" name ".yaml"; printf "%s", buf > f; close(f) }
        name = ""; buf = ""
    }
    /^---[ \t]*$/ { flush(); next }
    { buf = buf $0 "\n" }
    /^  name: / && name == "" { name = $2 }
    END { flush() }
' "$ALL_CRDS"

for entry in "${CRDS[@]}"; do
    IFS='|' read -r crd_file _ <<< "$entry"
    [ -s "${CRDS_DIR}/${crd_file}" ] || { echo "ERROR: $crd_file not found in Rook crds.yaml" >&2; exit 1; }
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
    pub use k8s_openapi::api::core::v1::ObjectReference;
    pub use k8s_openapi::apimachinery::pkg::apis::meta::v1::Condition;
    pub use k8s_openapi::apimachinery::pkg::util::intstr::IntOrString;
}

EOF

echo -e "$LIB_RS" >> "${SRC_DIR}/lib.rs"

# Create Cargo.toml only if missing, so manual version bumps survive regeneration
if [ ! -f "${CRATE_DIR}/Cargo.toml" ]; then
    cat > "${CRATE_DIR}/Cargo.toml" <<'EOF'
[package]
name = "crd-rs-rook"
version = "0.1.0"
edition = "2021"
license = "Apache-2.0"
repository = "https://github.com/nudibranches-tech/crd-rs"
description = "Kubernetes CRD bindings for Rook Ceph"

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
cargo fmt -p crd-rs-rook

echo "==> Running cargo check..."
K8S_OPENAPI_ENABLED_VERSION=1.32 cargo check -p crd-rs-rook
echo "==> Rook crate compiles successfully."
