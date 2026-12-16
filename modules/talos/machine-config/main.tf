# Used to keep a nonsensitive copy of the full config (secrets printed in every plan).
# The reviewable diff is the sanitized config (sanitize.tf). Forget it without a destroy
# plan, which would print the old value once more.
removed {
  from = terraform_data.machine_configuration
  lifecycle {
    destroy = false
  }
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
      workload_isolation = var.workload_isolation
    }),
    # controlplane
    var.machine_type != "controlplane" ? null : templatefile("${local.templates_dir}/controlplane.yaml", {
      cluster_config      = var.cluster_config
      cert_sans           = var.cert_sans
      kube_authentication = local.kube_authentication
      inline_manifests    = local.inline_manifests
      cni = {
        flannel_disabled    = var.cni.name != "flannel"
        kube_proxy_disabled = var.cni.kube_proxy_disabled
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
      condition     = !local.talos_contract_1_14 || length(var.extra_mounts) == 0
      error_message = "extra_mounts (machine.kubelet.extraMounts) has no equivalent in the v1.14 KubeletConfig document. Use talos_version < v1.14 or drop extra_mounts."
    }
    precondition {
      condition     = local.talos_contract_1_14 || var.workload_isolation == null
      error_message = "workload_isolation (SecurityProfileConfig) requires talos_version >= v1.14."
    }
    precondition {
      condition     = length(var.inline_manifests) == 0 || local.talos_contract_1_14
      error_message = "inline_manifests (KubeInlineManifestConfig) requires talos_version >= v1.14."
    }
    precondition {
      condition     = !local.cilium_inline || !contains(keys(var.inline_manifests), "cilium")
      error_message = "inline_manifests: name \"cilium\" is used by the Cilium CNI manifest."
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

# All inline manifests (user + Cilium CNI), name => manifest. Trailing whitespace stripped: a single
# trailing space makes YAML encoders (Talos provider, yq) write the whole manifest as one quoted
# string instead of a readable block. It only changes values ending in blanks (e.g. "key: "), which
# parse the same.
locals {
  inline_manifests = {
    for name, manifest in merge(var.inline_manifests, local.cilium_inline ? { cilium = local.cilium_manifest } : {}) :
    name => replace(manifest, "/[ \t]+(\n|$)/", "$1")
  }
}

# Patch templates per Talos config contract (templates/<contract>/), the newest set <= talos_version.
# null talos_version = provider default contract (v1.14 with talos provider 0.12).
locals {
  talos_contract_1_14 = var.talos_version == null || local.talos_version_1_14
  templates_dir       = "${path.module}/templates/${local.talos_contract_1_14 ? "v1.14" : "v1.12"}"
}

# v1.14 contract: OIDC as structured authentication (KubeAuthenticationConfig), keeping the
# semantics of the previous kube-apiserver --oidc-* flags so usernames/groups (RBAC subjects) don't change.
# https://kubernetes.io/docs/reference/access-authn-authz/authentication/#using-authentication-configuration
locals {
  oidc                = try(var.cluster_config.oidc, null)
  oidc_username_claim = try(coalesce(local.oidc.username_claim, "sub"), null)
  # --oidc-username-prefix: unset = "<issuer-url>#" unless the claim is email, "-" = no prefix
  oidc_username_prefix = local.oidc == null ? null : (
    local.oidc.username_prefix == "-" ? "" :
    local.oidc.username_prefix != null ? local.oidc.username_prefix :
    local.oidc_username_claim == "email" ? "" : "${local.oidc.issuer_url}#"
  )

  # KubeAuthenticationConfig.configuration is replaced as a whole: keep the v1.14 default anonymous access
  kube_authentication = local.oidc == null ? null : {
    anonymous = {
      enabled    = true
      conditions = [{ path = "/livez" }, { path = "/readyz" }, { path = "/healthz" }]
    }
    jwt = [{
      issuer = {
        url       = local.oidc.issuer_url
        audiences = [local.oidc.client_id]
      }
      claimMappings = merge(
        { username = { claim = local.oidc_username_claim, prefix = local.oidc_username_prefix } },
        local.oidc.groups_claim == null ? {} : { groups = { claim = local.oidc.groups_claim, prefix = local.oidc.groups_prefix != null ? local.oidc.groups_prefix : "" } },
      )
    }]
  }
}
