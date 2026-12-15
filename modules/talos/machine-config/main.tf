resource "terraform_data" "machine_configuration" {
  input = nonsensitive(data.talos_machine_configuration.this.machine_configuration)
}

data "talos_machine_configuration" "this" {
  cluster_name     = var.cluster_config.cluster_name
  machine_type     = var.machine_type
  cluster_endpoint = var.cluster_config.cluster_endpoint
  machine_secrets  = var.cluster_config.machine_secrets
  kubernetes_version = var.kubernetes_version
  talos_version    = var.talos_version

  config_patches = compact([
    # common
    templatefile("${local.templates_dir}/common.yaml", {
      nics = var.nics
      machine_type = var.machine_type
      cluster_config = var.cluster_config
      install_disk = var.install_disk
      install_image = var.install_image
      node_labels = var.node_labels
      node_annotations = var.node_annotations
      node_taints = var.node_taints
      extra_mounts = var.extra_mounts
    }),
    # controlplane
    var.machine_type != "controlplane" ? null : templatefile("${local.templates_dir}/controlplane.yaml", {
      cluster_config = var.cluster_config
      cert_sans      = var.cert_sans
      cni = {
        flannel_disabled    = var.cni.name != "flannel"
        kube_proxy_disabled = var.cni.kube_proxy_disabled
        inline_manifest     = local.cilium_manifest
      }
    }),
    # bootstrap controlplane
    var.bootstrap == false ? null : templatefile("${local.templates_dir}/bootstrap.yaml", {}),
    # worker (optional, currently just common, but can be extended)
    var.machine_type == "worker" ? templatefile("${local.templates_dir}/worker.yaml", {}) : null,
    # extra patches (e.g. UserVolumeConfig)
    length(var.extra_config_patches) > 0 ? join("\n---\n", var.extra_config_patches) : null,
  ])

  # https://docs.siderolabs.com/kubernetes-guides/cni/deploying-cilium - see README.md#cni
  lifecycle {
    precondition {
      condition     = (var.cni.name == "flannel" && !var.cni.kube_proxy_disabled) || local.talos_version_1_14
      error_message = "Non-default cni (name != flannel or kube_proxy_disabled) requires talos_version >= v1.14 (KubeFlannelCNIConfig / KubeProxyConfig / KubeInlineManifestConfig documents)."
    }
    precondition {
      condition     = length(local.cilium_reserved_values_set) == 0
      error_message = "cni.cilium.values must not set Talos required values (set by the module): ${join(", ", local.cilium_reserved_values_set)}."
    }
    precondition {
      condition     = !local.cilium_enabled || !local.cilium_bpf_masquerade
      error_message = "Cilium bpf.masquerade=true breaks CoreDNS with Talos hostDNS forwardKubeDNSToHost=true (default). See https://github.com/siderolabs/talos/pull/9200."
    }
    precondition {
      condition     = !local.cilium_inline || !local.cilium_hubble_helm_tls
      error_message = "Cilium Hubble TLS with hubble.tls.auto.method=helm (chart default) generates new certs on every render, Talos inline manifests are create-only. Set hubble.enabled=false or hubble.tls.auto.method=cronJob|certmanager."
    }
  }
}

locals {
  # [major, minor] of var.talos_version, e.g. v1.14.1
  talos_version_parts = var.talos_version == null ? null : [for p in regex("^v?(\\d+)\\.(\\d+)", var.talos_version) : tonumber(p)]
  talos_version_1_14  = try(local.talos_version_parts[0] > 1 || local.talos_version_parts[1] >= 14, false)
}

# Patch templates per Talos config contract (templates/<contract>/), the newest set <= talos_version.
# null talos_version = provider default contract (v1.14 with talos provider 0.12).
locals {
  templates_dir = "${path.module}/templates/${var.talos_version == null || local.talos_version_1_14 ? "v1.14" : "v1.12"}"
}
