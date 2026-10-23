# Apply-only module: applies a pre-generated machine configuration to a node
# and optionally bootstraps it. Config generation lives in ../machine-config;
# callers generate configs separately and pass the rendered YAML in via
# var.machine_configuration_input.

#https://github.com/ionfury/homelab-modules/blob/main/modules/talos-cluster/apply.tf#L6
resource "talos_machine_configuration_apply" "this" {
  client_configuration        = var.cluster_config.client_configuration
  machine_configuration_input = var.machine_configuration_input
  node                        = var.ip

  # on_destroy = {
  #   # https://registry.terraform.io/providers/siderolabs/talos/latest/docs/resources/machine_configuration_apply#nested-schema-for-on_destroy
  #   #reset = true
  # }
}

resource "talos_machine_bootstrap" "this" {
  count = var.bootstrap ? 1 : 0
  depends_on = [
    talos_machine_configuration_apply.this
  ]
  node                 = var.ip
  client_configuration = var.cluster_config.client_configuration
}

# data "talos_cluster_health" "this" {
#   count = var.bootstrap ? 1 : 0
#   depends_on = [talos_machine_bootstrap.this]
#   client_configuration = var.cluster_config.client_configuration
#   control_plane_nodes = [local.node_ip]
#   endpoints = [var.cluster_config.cluster_endpoint]
# }
