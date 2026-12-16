variable "cluster_config" {
  type = object({
    cluster_name = string
    machine_secrets = any
    client_configuration = any
    cluster_endpoint = string
    allow_scheduling_on_control_planes = bool
    metrics_server_enabled = bool
    network = object({
      cidr = string
    })
    vip_ip = string
    vip_dns = string
    registries_config = any
    oidc = optional(object({
      issuer_url      = string
      client_id       = string
      username_claim  = optional(string)
      groups_claim    = optional(string)
      username_prefix = optional(string)
      groups_prefix   = optional(string)
    }))
  })
}
# https://docs.siderolabs.com/talos/v1.12/getting-started/support-matrix
variable "kubernetes_version" {}
variable "machine_type" {
  type = string
}
variable "bootstrap" {
  type = bool
}
variable "cert_sans" {
  type        = list(string)
  default     = []
  description = "Extra certSANs (e.g. node DNS name + node IP) added to apiServer and machine certs, in addition to the VIP DNS/IP."
}
variable "sanitized_config_path" {
  type        = string
  default     = null
  description = "If set, write the sanitized (secrets redacted) machine config to this file path. Lets callers commit/diff the config without their own local_file resource."
}
variable "install_disk" {}
variable "install_image" {}
#variable "hostname" {}
variable "nics" {
  type = map(object({
    mac: string
    static_ip = optional(string)
    route_metric = optional(number, 0)
    network: object({
      nameservers = optional(set(string))
      gateway = optional(string)
      cidr = string
    })
  }))
}
# https://www.talos.dev/v1.9/reference/configuration/v1alpha1/config/#Config.machine
variable "node_labels" {
  type = map(string)
  default = {}
}
variable "node_annotations" {
  type = map(string)
  default = {}
}
variable "node_taints" {
  type = map(string)
  default = {}
}
variable "extra_mounts" {
  type = list(object({
    destination = string
    source      = string
    type        = string
    options     = list(string)
  }))
  default = []
}

# Talos inline manifests (KubeInlineManifestConfig, talos_version >= v1.14), name => manifest YAML.
# Controlplane only, the same on every controlplane node. Rendered as readable YAML blocks.
# Talos only creates missing resources, sync changes with: talosctl upgrade-k8s --to <current version>
variable "inline_manifests" {
  type        = map(string)
  default     = {}
  description = "Talos inline manifests (name => manifest YAML), controlplane only"
}

variable "extra_config_patches" {
  type        = list(string)
  default     = []
  description = "Additional raw YAML config patches (e.g. UserVolumeConfig)"
}

# Talos version contract for the generated config (talos_machine_configuration.talos_version).
# null = provider default. Required (>= v1.14) for non-default cni.
variable "talos_version" {
  type    = string
  default = null
}

# CNI - see README.md#cni
# name: flannel (Talos default) | cilium (Talos inline manifest) | none (CNI managed externally)
variable "cni" {
  default = {}
  type = object({
    name                = optional(string, "flannel")
    kube_proxy_disabled = optional(bool, false)
    cilium = optional(object({
      version = string
      values  = optional(list(string), [])
      # false = cni none without the Cilium manifest (e.g. migration from flannel)
      inline_manifest = optional(bool, true)
      namespace       = optional(string, "kube-system")
      # helm template target, defaults to var.kubernetes_version
      kubernetes_version = optional(string)
    }))
  })

  validation {
    condition     = contains(["flannel", "cilium", "none"], var.cni.name)
    error_message = "cni.name must be one of: flannel, cilium, none."
  }

  validation {
    condition     = var.cni.name != "cilium" || var.cni.cilium != null
    error_message = "cni.cilium must be set when cni.name is cilium."
  }
}

# SecurityProfileConfig.workloadIsolation (talos_version >= v1.14). null = Talos default for the
# contract (true for v1.14). In-tree (non-CSI) iSCSI volumes don't work with isolation.
variable "workload_isolation" {
  type    = bool
  default = null
}
