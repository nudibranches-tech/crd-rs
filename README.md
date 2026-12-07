# crd-rs

Rust bindings for Kubernetes Custom Resource Definitions (CRDs), auto-generated with [kopium](https://github.com/kube-rs/kopium).

## Crates

| Crate | Upstream | Source Version |
|-------|----------|----------------|
| `crd-rs-cnpg` | [CloudNativePG](https://github.com/cloudnative-pg/cloudnative-pg) | `v1.30.2` |
| `crd-rs-cilium` | [Cilium](https://github.com/cilium/cilium) | `v1.20.5` |
| `crd-rs-barman-cloud` | [Plugin Barman Cloud](https://github.com/cloudnative-pg/plugin-barman-cloud) | `v0.16.0` |
| `crd-rs-kubevirt` | [KubeVirt](https://github.com/kubevirt/kubevirt) | `v1.10.0` |
| `crd-rs-kubevirt-cdi` | [Containerized Data Importer](https://github.com/kubevirt/containerized-data-importer) | `v1.67.0` |
| `crd-rs-gateway-api` | [Gateway API](https://github.com/kubernetes-sigs/gateway-api) | `v1.6.1` |
| `crd-rs-cert-manager` | [cert-manager](https://github.com/cert-manager/cert-manager) | `v1.21.3` |
| `crd-rs-istio` | [Istio](https://github.com/istio/istio) | `1.30.9` |
| `crd-rs-keda` | [KEDA](https://github.com/kedacore/keda) | `v2.21.1` |
| `crd-rs-snapshot` | [external-snapshotter](https://github.com/kubernetes-csi/external-snapshotter) | `v8.7.1` |
| `crd-rs-agent-sandbox` | [agent-sandbox](https://github.com/kubernetes-sigs/agent-sandbox) | `v1.0.13` |
| `crd-rs-slinky` | [Slinky slurm-operator](https://github.com/SlinkyProject/slurm-operator) | `v1.3.0` |
| `crd-rs-arc` | [Actions Runner Controller (gha-runner-scale-set)](https://github.com/actions/actions-runner-controller) | `gha-runner-scale-set-0.15.1` |
| `crd-rs-rabbitmq` | [RabbitMQ Cluster Operator](https://github.com/rabbitmq/cluster-operator) | `v2.23.0` |

## Usage

Add the crate you need as a dependency. You must also depend on `k8s-openapi`:

```toml
[dependencies]
crd-rs-cnpg = "0.3"
crd-rs-cilium = "0.4"
crd-rs-barman-cloud = "0.2"
crd-rs-kubevirt = "0.4"
crd-rs-kubevirt-cdi = "0.3"
crd-rs-gateway-api = "0.1"
crd-rs-cert-manager = "0.1"
crd-rs-istio = "0.1"
crd-rs-keda = "0.1"
crd-rs-snapshot = "0.1"
crd-rs-agent-sandbox = "0.1"
crd-rs-slinky = "0.1"
crd-rs-arc = "0.1"
crd-rs-rabbitmq = "0.1"
k8s-openapi = { version = "0.28", features = ["v1_36"] } # or another version as stated in k8s-openapi
```

```rust
use crd_rs_cnpg::cluster::Cluster;
use crd_rs_cilium::network_policy::CiliumNetworkPolicy;
use crd_rs_barman_cloud::object_store::ObjectStore;
use crd_rs_kubevirt::virtual_machine::VirtualMachine;
use crd_rs_kubevirt_cdi::data_volume::DataVolume;
```

## Updating CRDs

CRDs are regenerated weekly via CI from the latest upstream releases. To update manually:

```sh
# Uses latest release by default
bash scripts/update-crds.sh
bash scripts/update-cilium-crds.sh
bash scripts/update-barman-cloud-crds.sh
bash scripts/update-kubevirt-crds.sh
bash scripts/update-cdi-crds.sh
bash scripts/update-gateway-api-crds.sh
bash scripts/update-cert-manager-crds.sh
bash scripts/update-istio-crds.sh
bash scripts/update-keda-crds.sh
bash scripts/update-snapshot-crds.sh
bash scripts/update-agent-sandbox-crds.sh
bash scripts/update-slinky-crds.sh
bash scripts/update-arc-crds.sh
bash scripts/update-rabbitmq-crds.sh

# Or pin to a specific version
CNPG_REF=v1.28.1 bash scripts/update-crds.sh
CILIUM_REF=v1.19.1 bash scripts/update-cilium-crds.sh
BARMAN_CLOUD_REF=v0.12.0 bash scripts/update-barman-cloud-crds.sh
KUBEVIRT_REF=v1.8.4 bash scripts/update-kubevirt-crds.sh
CDI_REF=v1.65.0 bash scripts/update-cdi-crds.sh
GATEWAY_API_REF=v1.6.0 bash scripts/update-gateway-api-crds.sh
CERT_MANAGER_REF=v1.20.0 bash scripts/update-cert-manager-crds.sh
ISTIO_REF=1.29.0 bash scripts/update-istio-crds.sh
KEDA_REF=v2.20.0 bash scripts/update-keda-crds.sh
SNAPSHOT_REF=v8.6.0 bash scripts/update-snapshot-crds.sh
AGENT_SANDBOX_REF=v1.0.12 bash scripts/update-agent-sandbox-crds.sh
SLINKY_REF=v1.2.0 bash scripts/update-slinky-crds.sh
ARC_REF=gha-runner-scale-set-0.15.0 bash scripts/update-arc-crds.sh
RABBITMQ_REF=v2.22.0 bash scripts/update-rabbitmq-crds.sh
```

Requires [kopium](https://github.com/kube-rs/kopium), [Go](https://go.dev/) (KubeVirt and
CDI CRD schemas are rendered from their upstream generators), and the
[GitHub CLI](https://cli.github.com/).

## Local development

The `.cargo/config.toml` sets `K8S_OPENAPI_ENABLED_VERSION=1.32` so standard commands work without extra env vars:

```sh
cargo check --workspace --all-targets
cargo clippy --workspace --all-targets -- -D warnings
cargo fmt --all -- --check
```

## License

Apache-2.0
