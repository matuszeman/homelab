# Applies a pre-generated machine configuration to a node and keeps its Talos OS version in sync
# (talos_machine, talos provider >= 0.12), optionally bootstraps it. Config generation lives in
# ../machine-config. Successor of ../machine (talos_machine_configuration_apply, config only).
#
# Changing var.image upgrades the node in place: pull + install image, cordon + drain, reboot,
# uncordon, then apply the config. Upgrade one node per apply (-target) - see README.md.
resource "talos_machine" "this" {
  node                  = var.ip
  client_configuration  = var.cluster_config.client_configuration
  machine_configuration = var.machine_configuration_input
  image                 = var.image
  drain_on_upgrade      = var.drain_on_upgrade
  kubeconfig_wo         = var.kubeconfig
}

resource "talos_machine_bootstrap" "this" {
  count = var.bootstrap ? 1 : 0
  depends_on = [
    talos_machine.this
  ]
  node                 = var.ip
  client_configuration = var.cluster_config.client_configuration
}
