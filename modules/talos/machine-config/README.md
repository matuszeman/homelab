# talos/machine-config

Renders a Talos machine configuration for one node (`talos_machine_configuration`) from
`cluster_config` (shared cluster secrets/identity) plus per-node inputs. Patches, from
`templates/<contract>/`:

| Patch               | Applied to                     |
|---------------------|--------------------------------|
| `common.yaml`       | all nodes                      |
| `controlplane.yaml` | controlplane nodes (incl. CNI) |
| `bootstrap.yaml`    | bootstrap controlplane node    |
| `worker.yaml`       | worker nodes                   |

## Config contract

`talos_version` is the Talos config contract, not the installed Talos version (`install_image`).
Keep it at the version the cluster was created with during OS upgrades, and bump it deliberately once
all nodes run at least that version. Bumping it regenerates the config: review the diff.

The template set is the newest one at or below the contract (`null` = provider default, v1.14 with
talos provider 0.12):

| Contract | Templates         | Status                                                   |
|----------|-------------------|----------------------------------------------------------|
| < v1.14  | `templates/v1.12` | v1alpha1 fields                                          |
| ≥ v1.14  | `templates/v1.14` | v1.14 documents (deprecated v1alpha1 fields not patched) |

`templates/v1.14` maps the patches to documents (a deprecated field and its document are mutually
exclusive):

| v1alpha1 (`templates/v1.12`)                                          | v1.14 document (`templates/v1.14`)                                                  |
|-----------------------------------------------------------------------|-------------------------------------------------------------------------------------|
| `machine.install`                                                     | `UnattendedInstallConfig` (CEL `disk.dev_path`)                                     |
| `machine.sysctls`                                                     | `SysctlConfig`                                                                      |
| `machine.kubelet.extraArgs`                                           | `KubeletConfig`                                                                     |
| `machine.nodeLabels`/`nodeAnnotations`/`nodeTaints`, `kubelet.nodeIP` | `KubeNodeConfig`                                                                    |
| `cluster.allowSchedulingOnControlPlanes`                              | `KubeNodeConfig`: CP taint and `exclude-from-external-load-balancers` label deleted |
| `machine.registries.config.<host>.auth`/`.tls`                        | `RegistryAuthConfig`/`RegistryTLSConfig` (named by host)                            |
| `cluster.apiServer.extraArgs`, `certSANs`                             | `KubeAPIServerConfig` (`certExtraSANs`)                                             |
| `cluster.apiServer.extraArgs.oidc-*`                                  | `KubeAuthenticationConfig` (same username/group semantics)                          |
| `cluster.extraManifests` (bootstrap)                                  | `KubeExternalManifestConfig`                                                        |
| `machine.kubelet.extraMounts`                                         | None: `extra_mounts` is rejected on v1.14                                           |
| `machine.network`, `machine.certSANs`, `cluster.etcd`                 | Unchanged (still v1alpha1)                                                          |

Defaults that change with the v1.14 contract (not patched by the module): `/var` (EPHEMERAL) mounted
`nosuid,nodev` (`VolumeConfig` `mount.secure`), weekly trim (`FilesystemTrimConfig`), workload isolation
(`SecurityProfileConfig`, set with `workload_isolation`).

`sanitize.sh` redacts the secret-bearing v1.14 documents (`DiscoveryIdentityConfig`, `Kube*CAConfig`,
`KubeServiceAccountConfig`, `KubeEtcdEncryptionConfig`, `RegistryAuthConfig`, `RegistryTLSConfig`).
Rollout plan: `locations/hml/cl1-cluster/talos-config-v1.14.md` (gitops repo).

`machine_configuration_sanitized` is the same config with secrets redacted (see `sanitize.tf`).

## CNI

```hcl
module "machine-config" {
  # ...
  talos_version = "v1.14.0"  # required (>= v1.14) for non-default cni
  cni = {
    name                = "cilium" # flannel (default) | cilium | none
    kube_proxy_disabled = true
    cilium = {
      version = "1.20.5"
      values  = [file("cilium-values.yaml")] # cluster choices only
      # inline_manifest    = false            # cni none without Cilium (migration from flannel)
      # namespace          = "kube-system"
      # kubernetes_version = "1.35.3"         # helm template target, default var.kubernetes_version
    }
  }
}
```

Defaults (`flannel`, kube-proxy enabled) render no extra documents.

Pass the **same `cni` value to every node** — the inline manifest must be identical on all
controlplane nodes.

### What the module encodes

From [Talos — Deploying Cilium](https://docs.siderolabs.com/kubernetes-guides/cni/deploying-cilium)
(Talos ≥ 1.14 config documents):

| Rule                                                                  | Implementation                                                                |
|-----------------------------------------------------------------------|-------------------------------------------------------------------------------|
| CNI none                                                              | `KubeFlannelCNIConfig` + `$patch: delete` (controlplane)                      |
| kube-proxy disabled                                                   | `KubeProxyConfig` `enabled: false` (controlplane)                             |
| Cilium installed by Talos, controlplane only, identical on all        | `KubeInlineManifestConfig` `cilium` (controlplane), `helm_template` per node  |
| `ipam.mode=kubernetes`, capabilities without `SYS_MODULE`, cgroup     | Talos required values, applied after user values                              |
| Without kube-proxy: `k8sServiceHost=localhost`, `k8sServicePort=7445` | Added when `kube_proxy_disabled` (KubePrism)                                  |
| Non-`kube-system` namespace isn't created by `helm template`          | Namespace object prepended (`pod-security.kubernetes.io/enforce: privileged`) |
| `helm template` targets an old Kubernetes version by default          | `kube_version` = `kubernetes_version`                                         |

### Plan-time checks (preconditions)

| Check                                                  | Why                                                                                                           |
|--------------------------------------------------------|---------------------------------------------------------------------------------------------------------------|
| Non-default `cni` requires `talos_version` ≥ v1.14     | Uses Talos 1.14 config documents                                                                              |
| `cni.cilium.values` must not set Talos required values | They are owned by the module                                                                                  |
| `bpf.masquerade=true` rejected                         | Breaks CoreDNS with `forwardKubeDNSToHost=true` ([talos#9200](https://github.com/siderolabs/talos/pull/9200)) |
| Hubble TLS `auto.method=helm` (chart default) rejected | New certs on every render; inline manifests are create-only                                                   |

Tests: `terraform test` (offline, providers mocked) — `tests/cni.tftest.hcl`.

### Day-2 operations

Talos only **creates missing** resources from inline manifests; it never updates them on a config
change. After changing the Cilium version or values, apply the config to all controlplane nodes
and sync manifests at the **current** Kubernetes version (prunes removed objects, Talos ≥ 1.13):

```shell
talosctl -n <cp-node> upgrade-k8s --to <current k8s version> --dry-run
talosctl -n <cp-node> upgrade-k8s --to <current k8s version>
```

Manual edits to Cilium objects are overwritten by the next `upgrade-k8s`.

### Not covered (yet)

- Gateway API (`gatewayAPI.enabled` needs the Gateway API CRDs installed first).
- Talos < 1.14 (`cluster.network.cni` / `cluster.proxy` / `cluster.inlineManifests`).
