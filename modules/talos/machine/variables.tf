variable "ip" {}
variable "cluster_config" {}
variable "machine_configuration_input" {
  description = "Rendered Talos machine configuration YAML to apply to the node (from ../machine-config)."
}
variable "bootstrap" {
  type    = bool
  default = false
}
