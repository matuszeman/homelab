# CNI rules from https://docs.siderolabs.com/kubernetes-guides/cni/deploying-cilium
# terraform test (offline, providers mocked)

mock_provider "talos" {}
mock_provider "local" {}
mock_provider "external" {
  mock_data "external" {
    defaults = { result = { sanitized = "" } }
  }
}
mock_provider "helm" {
  mock_data "helm_template" {
    defaults = { manifest = "apiVersion: v1\nkind: ServiceAccount\nmetadata:\n  name: cilium\n" }
  }
}

variables {
  cluster_config = {
    cluster_name = "test"
    machine_secrets = {
      certs = {
        etcd               = { cert = "x", key = "x" }
        k8s                = { cert = "x", key = "x" }
        k8s_aggregator     = { cert = "x", key = "x" }
        k8s_serviceaccount = { key = "x" }
        os                 = { cert = "x", key = "x" }
      }
      cluster    = { id = "x", secret = "x" }
      secrets    = { bootstrap_token = "x", secretbox_encryption_secret = "x" }
      trustdinfo = { token = "x" }
    }
    client_configuration               = {}
    cluster_endpoint                   = "https://cl.example:6443"
    allow_scheduling_on_control_planes = true
    metrics_server_enabled             = true
    network                            = { cidr = "192.168.128.0/22" }
    vip_ip                             = "192.168.128.33"
    vip_dns                            = "cl.example"
    registries_config                  = {}
  }
  kubernetes_version = "1.35.3"
  machine_type       = "controlplane"
  bootstrap          = false
  install_disk       = "/dev/sda"
  install_image      = "factory.talos.dev/installer/test:v1.14.0"
  nics               = {}

  cilium = {
    version = "1.20.5"
    values  = ["hubble:\n  enabled: false\n"]
  }
}

run "defaults_unchanged" {
  command = plan

  assert {
    condition     = length(data.talos_machine_configuration.this.config_patches) == 2
    error_message = "Default cni must not add patches."
  }
  assert {
    condition = alltrue([for p in data.talos_machine_configuration.this.config_patches :
      !strcontains(p, "KubeFlannelCNIConfig") && !strcontains(p, "KubeProxyConfig") && !strcontains(p, "KubeInlineManifestConfig")
    ])
    error_message = "Default cni must not render CNI documents."
  }
  assert {
    condition     = data.talos_machine_configuration.this.talos_version == null
    error_message = "talos_version must default to the provider default."
  }
}

run "cilium_controlplane" {
  command = plan

  variables {
    talos_version = "v1.14.0"
    cni = {
      name                = "cilium"
      kube_proxy_disabled = true
      cilium              = var.cilium
    }
  }

  assert {
    condition = alltrue([for d in ["kind: KubeFlannelCNIConfig\n$patch: delete", "kind: KubeProxyConfig\nenabled: false", "kind: KubeInlineManifestConfig\nname: cilium"] :
      strcontains(data.talos_machine_configuration.this.config_patches[1], d)
    ])
    error_message = "Controlplane must disable flannel + kube-proxy and carry the cilium inline manifest."
  }
  assert {
    condition     = strcontains(data.talos_machine_configuration.this.config_patches[1], "\n  kind: ServiceAccount\n")
    error_message = "Inline manifest must be embedded as an indented block."
  }
  assert {
    condition     = data.helm_template.cilium[0].namespace == "kube-system" && data.helm_template.cilium[0].kube_version == "1.35.3"
    error_message = "Cilium must render into kube-system for the node kubernetes_version."
  }
  assert {
    condition = alltrue([for k, v in { kubeProxyReplacement = true, k8sServiceHost = "localhost", k8sServicePort = 7445 } :
      merge([for d in data.helm_template.cilium[0].values : yamldecode(d)]...)[k] == v
    ])
    error_message = "Talos required values (KubePrism, KPR) must be applied last."
  }
}

run "cilium_with_kube_proxy" {
  command = plan

  variables {
    talos_version = "v1.14.0"
    cni = {
      name   = "cilium"
      cilium = var.cilium
    }
  }

  assert {
    condition     = !strcontains(data.talos_machine_configuration.this.config_patches[1], "KubeProxyConfig")
    error_message = "kube-proxy must stay enabled."
  }
  assert {
    condition     = !can(merge([for d in data.helm_template.cilium[0].values : yamldecode(d)]...).k8sServiceHost)
    error_message = "KubePrism values only without kube-proxy."
  }
}

run "cilium_worker" {
  command = plan

  variables {
    machine_type  = "worker"
    talos_version = "v1.14.0"
    cni = {
      name                = "cilium"
      kube_proxy_disabled = true
      cilium              = var.cilium
    }
  }

  assert {
    condition = alltrue([for p in data.talos_machine_configuration.this.config_patches :
      !strcontains(p, "KubeFlannelCNIConfig") && !strcontains(p, "KubeInlineManifestConfig")
    ])
    error_message = "CNI documents and inline manifests are controlplane only."
  }
}

run "cilium_phase1_without_manifest" {
  command = plan

  variables {
    talos_version = "v1.14.0"
    cni = {
      name                = "cilium"
      kube_proxy_disabled = true
      cilium              = merge(var.cilium, { inline_manifest = false })
    }
  }

  assert {
    condition = (
      strcontains(data.talos_machine_configuration.this.config_patches[1], "kind: KubeFlannelCNIConfig") &&
      !strcontains(data.talos_machine_configuration.this.config_patches[1], "KubeInlineManifestConfig") &&
      length(data.helm_template.cilium) == 0
    )
    error_message = "inline_manifest=false must disable flannel without rendering Cilium."
  }
}

run "cilium_custom_namespace" {
  command = plan

  variables {
    talos_version = "v1.14.0"
    cni = {
      name   = "cilium"
      cilium = merge(var.cilium, { namespace = "cilium" })
    }
  }

  assert {
    condition = alltrue([for s in ["\"kind\": \"Namespace\"", "\"name\": \"cilium\"", "\"pod-security.kubernetes.io/enforce\": \"privileged\""] :
      strcontains(data.talos_machine_configuration.this.config_patches[1], s)
    ])
    error_message = "Custom namespace must be created with privileged pod security."
  }
}

run "requires_talos_1_14" {
  command = plan

  variables {
    talos_version = "v1.12.6"
    cni = {
      name   = "cilium"
      cilium = var.cilium
    }
  }

  expect_failures = [data.talos_machine_configuration.this]
}

run "requires_talos_version" {
  command = plan

  variables {
    cni = {
      name                = "flannel"
      kube_proxy_disabled = true
    }
  }

  expect_failures = [data.talos_machine_configuration.this]
}

run "rejects_reserved_values" {
  command = plan

  variables {
    talos_version = "v1.14.0"
    cni = {
      name   = "cilium"
      cilium = merge(var.cilium, { values = ["hubble:\n  enabled: false\n", "k8sServicePort: 6443\n"] })
    }
  }

  expect_failures = [data.talos_machine_configuration.this]
}

run "rejects_bpf_masquerade" {
  command = plan

  variables {
    talos_version = "v1.14.0"
    cni = {
      name   = "cilium"
      cilium = merge(var.cilium, { values = ["hubble:\n  enabled: false\nbpf:\n  masquerade: true\n"] })
    }
  }

  expect_failures = [data.talos_machine_configuration.this]
}

run "rejects_hubble_helm_tls" {
  command = plan

  variables {
    talos_version = "v1.14.0"
    cni = {
      name   = "cilium"
      cilium = merge(var.cilium, { values = [] })
    }
  }

  expect_failures = [data.talos_machine_configuration.this]
}

run "accepts_hubble_cronjob_tls" {
  command = plan

  variables {
    talos_version = "v1.14.0"
    cni = {
      name   = "cilium"
      cilium = merge(var.cilium, { values = ["hubble:\n  tls:\n    auto:\n      method: cronJob\n"] })
    }
  }

  assert {
    condition     = length(data.helm_template.cilium) == 1
    error_message = "hubble.tls.auto.method=cronJob must be accepted."
  }
}

run "contract_v1_12_templates" {
  command = plan

  variables {
    talos_version = "v1.12.6"
  }

  assert {
    condition     = strcontains(data.talos_machine_configuration.this.config_patches[1], "exclude-from-external-load-balancers:\n      $patch: delete")
    error_message = "v1.12 contract must delete the controlplane exclude-from-external-load-balancers label when scheduling on controlplanes."
  }
  assert {
    condition     = !strcontains(data.talos_machine_configuration.this.config_patches[1], "kind: ")
    error_message = "v1.12 contract templates must not render v1.14 documents."
  }
}

run "contract_v1_14_templates" {
  command = plan

  variables {
    talos_version = "v1.14.8"
  }

  assert {
    condition = alltrue([for d in ["kind: UnattendedInstallConfig", "kind: KubeletConfig", "kind: KubeNodeConfig", "kind: SysctlConfig"] :
      strcontains(data.talos_machine_configuration.this.config_patches[0], d)
    ])
    error_message = "v1.14 contract must use the install/kubelet/node/sysctl documents."
  }
  assert {
    condition = alltrue([for f in ["\n  install:", "\n  kubelet:", "\n  nodeLabels:", "\n  sysctls:", "\n  registries:"] :
      !strcontains(data.talos_machine_configuration.this.config_patches[0], f)
    ])
    error_message = "v1.14 contract must not patch the deprecated v1alpha1 machine fields (mutually exclusive with the documents)."
  }
  assert {
    condition = (
      strcontains(data.talos_machine_configuration.this.config_patches[1], "kind: KubeAPIServerConfig") &&
      !strcontains(data.talos_machine_configuration.this.config_patches[1], "apiServer:") &&
      !strcontains(data.talos_machine_configuration.this.config_patches[1], "allowSchedulingOnControlPlanes:")
    )
    error_message = "v1.14 contract must configure the API server via KubeAPIServerConfig."
  }
  assert {
    condition     = strcontains(data.talos_machine_configuration.this.config_patches[1], "kind: KubeNodeConfig\nlabels:\n  node.kubernetes.io/exclude-from-external-load-balancers:\n    $patch: delete\ntaints:\n  node-role.kubernetes.io/control-plane:\n    $patch: delete")
    error_message = "Scheduling on controlplanes must drop the default CP label and taint from KubeNodeConfig."
  }
  assert {
    condition     = !strcontains(data.talos_machine_configuration.this.config_patches[0], "SecurityProfileConfig")
    error_message = "workload_isolation = null must keep the Talos default (no SecurityProfileConfig patch)."
  }
}

run "contract_v1_14_bootstrap_manifests" {
  command = plan

  variables {
    talos_version = "v1.14.8"
    bootstrap     = true
  }

  assert {
    condition     = strcontains(data.talos_machine_configuration.this.config_patches[2], "kind: KubeExternalManifestConfig\nname: metrics-server") && !strcontains(data.talos_machine_configuration.this.config_patches[2], "extraManifests:")
    error_message = "v1.14 bootstrap manifests must use KubeExternalManifestConfig."
  }
}

run "contract_v1_14_oidc_keeps_flag_semantics" {
  command = plan

  variables {
    talos_version = "v1.14.8"
    cluster_config = merge(var.cluster_config, {
      oidc = { issuer_url = "https://auth.example", client_id = "cl", username_claim = null, groups_claim = "groups", username_prefix = null, groups_prefix = null }
    })
  }

  assert {
    condition = (
      local.kube_authentication.jwt[0].claimMappings.username.claim == "sub" &&
      local.kube_authentication.jwt[0].claimMappings.username.prefix == "https://auth.example#" &&
      local.kube_authentication.jwt[0].claimMappings.groups.prefix == "" &&
      local.kube_authentication.jwt[0].issuer.audiences[0] == "cl"
    )
    error_message = "OIDC must map to structured authentication with the --oidc-* flag defaults (username claim sub, prefix '<issuer>#')."
  }
}

run "contract_v1_14_oidc_no_prefix" {
  command = plan

  variables {
    talos_version = "v1.14.8"
    cluster_config = merge(var.cluster_config, {
      oidc = { issuer_url = "https://auth.example", client_id = "cl", username_claim = "preferred_username", groups_claim = null, username_prefix = "-", groups_prefix = null }
    })
  }

  assert {
    condition     = local.kube_authentication.jwt[0].claimMappings.username.prefix == "" && !can(local.kube_authentication.jwt[0].claimMappings.groups)
    error_message = "--oidc-username-prefix=- must map to an empty prefix; no groups mapping without groups_claim."
  }
}

run "contract_v1_14_workload_isolation" {
  command = plan

  variables {
    talos_version      = "v1.14.8"
    workload_isolation = false
  }

  assert {
    condition     = strcontains(data.talos_machine_configuration.this.config_patches[0], "kind: SecurityProfileConfig\nworkloadIsolation: false")
    error_message = "workload_isolation must render SecurityProfileConfig."
  }
}

run "rejects_workload_isolation_on_v1_12" {
  command = plan

  variables {
    talos_version      = "v1.12.6"
    workload_isolation = false
  }

  expect_failures = [data.talos_machine_configuration.this]
}

run "rejects_extra_mounts_on_v1_14" {
  command = plan

  variables {
    talos_version = "v1.14.8"
    extra_mounts  = [{ destination = "/var/mnt", source = "/var/mnt", type = "bind", options = ["bind", "rw"] }]
  }

  expect_failures = [data.talos_machine_configuration.this]
}

run "inline_manifests_readable_block" {
  command = plan

  variables {
    talos_version    = "v1.14.8"
    inline_manifests = { example = "apiVersion: v1 \nkind: ConfigMap\nmetadata:\n  name: example\t\n" }
  }

  assert {
    condition = strcontains(data.talos_machine_configuration.this.config_patches[1],
    "kind: KubeInlineManifestConfig\nname: example\nmanifest: |\n  apiVersion: v1\n  kind: ConfigMap\n  metadata:\n    name: example\n")
    error_message = "Inline manifests must be indented YAML blocks without trailing whitespace."
  }
}

run "inline_manifests_controlplane_only" {
  command = plan

  variables {
    machine_type     = "worker"
    talos_version    = "v1.14.8"
    inline_manifests = { example = "apiVersion: v1\nkind: ConfigMap\n" }
  }

  assert {
    condition     = alltrue([for p in data.talos_machine_configuration.this.config_patches : !strcontains(p, "KubeInlineManifestConfig")])
    error_message = "Inline manifests are controlplane only."
  }
}

run "rejects_inline_manifests_on_v1_12" {
  command = plan

  variables {
    talos_version    = "v1.12.6"
    inline_manifests = { example = "apiVersion: v1\nkind: ConfigMap\n" }
  }

  expect_failures = [data.talos_machine_configuration.this]
}

run "rejects_inline_manifest_named_cilium" {
  command = plan

  variables {
    talos_version = "v1.14.8"
    cni = {
      name                = "cilium"
      kube_proxy_disabled = true
      cilium              = var.cilium
    }
    inline_manifests = { cilium = "apiVersion: v1\nkind: ConfigMap\n" }
  }

  expect_failures = [data.talos_machine_configuration.this]
}
