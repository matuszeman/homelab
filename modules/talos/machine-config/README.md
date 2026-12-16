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

## Inline manifests

Talos `KubeInlineManifestConfig` documents (`talos_version` ≥ v1.14), controlplane nodes only:

```hcl
inline_manifests = {
  my-config = file("my-config.yaml")   # name => manifest YAML (multi-document is fine)
}
```

Every inline manifest, including the Cilium CNI one (name `cilium`, reserved), is rendered the same
way: as a readable YAML block (`manifest: |`), with trailing whitespace stripped. A single trailing
space would make the YAML encoders (Talos provider, yq) write the whole manifest as one quoted
`"...\n..."` string. Values that end in blanks (e.g. `key: `) parse the same without them.

Talos only creates missing objects from inline manifests; sync changes with
`talosctl upgrade-k8s --to <current k8s version>` (see [Day-2 operations](#day-2-operations)).
Pass the same `inline_manifests` to every controlplane node.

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
      # inline_manifest    = false            # Cilium values without the manifest (prefer name = "none")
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

### Switching CNI: flannel ⇄ Cilium (existing cluster)

A node goes through three `cni.name` values, in either direction: `flannel` ⇄ `none` ⇄ `cilium`.
`none` isn't migration-specific: it's also the setting for a CNI installed outside Talos.

| `cni.name` | Talos manages                                   |
|------------|-------------------------------------------------|
| `flannel`  | flannel + kube-proxy (default)                  |
| `none`     | no CNI, kube-proxy off                          |
| `cilium`   | Cilium (inline manifest), no flannel/kube-proxy |

Keep the CNI name per node in the root module and pass the cluster-wide Cilium settings to every
node (they are only rendered for `cilium`):

```hcl
cni = {
  name                = each.value.cni                # flannel | none | cilium
  kube_proxy_disabled = each.value.cni != "flannel"
  cilium              = local.cilium                  # { version, values }
}
```

Move **one node per `terraform apply`**, no `-target`. Talos behaviour the procedure relies on:

- A config change never deletes running manifests: moving a node to `none` keeps the current CNI
  running, only Talos stops managing it. Safe and reboot-free on any number of nodes.
- On a config change and on boot Talos **creates** missing manifest objects (e.g. flannel after a
  move to `flannel`, Cilium after a move to `cilium`; the first moved control plane creates them).
- `talosctl upgrade-k8s --to <current k8s>` re-applies the manifests in the config and **prunes**
  objects Talos applied that are no longer in it (Talos ≥ 1.13). Don't run it while nodes are on
  different CNI names.
- `/etc/cni` is a tmpfs and Cilium's BPF state doesn't survive a reboot: a rolling reboot clears
  the old CNI's config, interfaces and rules.
- Cilium renames other CNI configs to `*.cilium_bak` (`cni.exclusive`): remove one CNI before the
  other one comes back.

**flannel → Cilium** (pod networking disrupted between steps 2 and 5):

1. All nodes to `none` (one apply each). Flannel and kube-proxy keep running.
2. Delete them: `kubectl -n kube-system delete ds kube-flannel kube-proxy` (plus `cm kube-flannel-cfg`
   and their RBAC / service accounts). New pods can't start until step 3.
3. All nodes to `cilium` (one apply each). The first one creates Cilium; `cilium status --wait`.
4. Rolling reboot, one node at a time (`talosctl reboot --wait`, wait for `Ready` and the agent).
5. Restart running pods without a CiliumEndpoint (they still use the old network).

**Cilium → flannel** (pod networking disrupted between steps 2 and 5):

1. All nodes to `none` (one apply each). Cilium keeps running.
2. Remove Cilium: `talosctl -n <cp> upgrade-k8s --to <current k8s> --dry-run`, check it prunes only
   the Cilium objects, then run it without `--dry-run`. New pods can't start until step 3.
3. All nodes to `flannel` (one apply each). The first one creates flannel and kube-proxy.
4. Rolling reboot, as above (clears `05-cilium.conflist`, `cilium_*` interfaces, BPF programs).
5. Restart pods that kept their Cilium networking. Then remove what the chart doesn't own: the
   Cilium CRDs (created by the operator), the `cilium-secrets` namespace.

Learned on a real run (flannel → Cilium, 3 control planes):

- Pods using Services break as soon as kube-proxy is pruned, not only after their node reboots.
  If the Terraform state backend runs in the cluster (e.g. behind its ingress), Terraform can't
  apply between step 2 and the reboots: move one node to `cilium` right after step 2, the rest
  after the reboots, and keep a `terraform state pull` copy.
- The reboots recreate every pod on the new CNI; step 5 is usually empty.
- `cilium-operator` tolerates every taint, so the scheduler keeps placing it on a node that is
  shutting down: delete the failed pods afterwards (`--field-selector=status.phase=Failed`).
- `upgrade-k8s` also applies pending updates of the other Talos-managed components (e.g. CoreDNS
  after a Talos upgrade). Apply those before step 2 with `--manifests-no-prune`, so no rolling update
  runs while new pods can't start.

Fresh clusters need none of this: start with the final `cni` value.

### Not covered (yet)

- Gateway API (`gatewayAPI.enabled` needs the Gateway API CRDs installed first).
- Talos < 1.14 (`cluster.network.cni` / `cluster.proxy` / `cluster.inlineManifests`).
