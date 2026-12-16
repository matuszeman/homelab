# Cilium CNI as a Talos inline manifest (Talos >= 1.14).
# Encodes https://docs.siderolabs.com/kubernetes-guides/cni/deploying-cilium - see README.md#cni

locals {
  cilium_enabled   = var.cni.name == "cilium"
  cilium_inline    = local.cilium_enabled && try(var.cni.cilium.inline_manifest, false)
  cilium_namespace = try(var.cni.cilium.namespace, "kube-system")

  # Talos required values. Applied after user values, so they always win.
  # (separate documents - merge() with a conditional map unifies all values to strings)
  cilium_talos_values = concat([
    yamlencode({
      ipam                 = { mode = "kubernetes" }
      kubeProxyReplacement = var.cni.kube_proxy_disabled
      securityContext = {
        capabilities = {
          # no SYS_MODULE - Talos doesn't allow loading kernel modules
          ciliumAgent      = ["CHOWN", "KILL", "NET_ADMIN", "NET_RAW", "IPC_LOCK", "SYS_ADMIN", "SYS_RESOURCE", "DAC_OVERRIDE", "FOWNER", "SETGID", "SETUID"]
          cleanCiliumState = ["NET_ADMIN", "SYS_ADMIN", "SYS_RESOURCE"]
        }
      }
      # Talos already mounts cgroupv2
      cgroup = {
        autoMount = { enabled = false }
        hostRoot  = "/sys/fs/cgroup"
      }
    }),
    ],
    # without kube-proxy the API server is reached via KubePrism
    var.cni.kube_proxy_disabled ? [yamlencode({ k8sServiceHost = "localhost", k8sServicePort = 7445 })] : [],
  )

  cilium_user_values = [for v in try(var.cni.cilium.values, []) : yamldecode(v)]

  # user values overriding Talos required values
  cilium_reserved_values_set = [for k, set in {
    "ipam.mode"                    = [for v in local.cilium_user_values : true if can(v.ipam.mode)]
    "kubeProxyReplacement"         = [for v in local.cilium_user_values : true if can(v.kubeProxyReplacement)]
    "k8sServiceHost"               = [for v in local.cilium_user_values : true if can(v.k8sServiceHost)]
    "k8sServicePort"               = [for v in local.cilium_user_values : true if can(v.k8sServicePort)]
    "securityContext.capabilities" = [for v in local.cilium_user_values : true if can(v.securityContext.capabilities)]
    "cgroup.autoMount"             = [for v in local.cilium_user_values : true if can(v.cgroup.autoMount)]
    "cgroup.hostRoot"              = [for v in local.cilium_user_values : true if can(v.cgroup.hostRoot)]
  } : k if length(set) > 0]

  # effective user values (last one wins, chart default otherwise)
  cilium_bpf_masquerade = try(reverse([for v in local.cilium_user_values : v.bpf.masquerade if can(v.bpf.masquerade)])[0], false)
  cilium_hubble_helm_tls = alltrue([
    try(reverse([for v in local.cilium_user_values : v.hubble.enabled if can(v.hubble.enabled)])[0], true),
    try(reverse([for v in local.cilium_user_values : v.hubble.tls.enabled if can(v.hubble.tls.enabled)])[0], true),
    try(reverse([for v in local.cilium_user_values : v.hubble.tls.auto.enabled if can(v.hubble.tls.auto.enabled)])[0], true),
    try(reverse([for v in local.cilium_user_values : v.hubble.tls.auto.method if can(v.hubble.tls.auto.method)])[0], "helm") == "helm",
  ])

  # helm template doesn't create the release namespace
  cilium_namespace_manifest = local.cilium_namespace == "kube-system" ? null : yamlencode({
    apiVersion = "v1"
    kind       = "Namespace"
    metadata = {
      name = local.cilium_namespace
      # Talos enforces baseline pod security, Cilium needs privileged
      labels = { "pod-security.kubernetes.io/enforce" = "privileged" }
    }
  })

  # Trailing whitespace stripped: a single trailing space makes YAML encoders (Talos provider, yq)
  # write the whole manifest as one quoted string instead of a readable block. Only changes values
  # with trailing blanks (e.g. "retry-timeout: " in hubble-relay-config), which parse the same.
  cilium_manifest = local.cilium_inline ? replace(join("\n---\n", compact([
    local.cilium_namespace_manifest,
    data.helm_template.cilium[0].manifest,
  ])), "/[ \t]+(\n|$)/", "$1") : null
}

data "helm_template" "cilium" {
  count = local.cilium_inline ? 1 : 0

  name         = "cilium"
  namespace    = local.cilium_namespace
  repository   = "https://helm.cilium.io/"
  chart        = "cilium"
  version      = var.cni.cilium.version
  kube_version = coalesce(var.cni.cilium.kubernetes_version, var.kubernetes_version)

  values = concat(var.cni.cilium.values, local.cilium_talos_values)
}
