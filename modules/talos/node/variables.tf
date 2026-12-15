variable "ip" {}
variable "cluster_config" {}
variable "machine_configuration_input" {
  description = "Rendered Talos machine configuration YAML to apply to the node (from ../machine-config)."
  sensitive   = true
}
variable "image" {
  description = "Talos installer image. The node is upgraded when it differs from the running version/schematic. null = OS version not managed."
  type        = string
  default     = null
}
variable "drain_on_upgrade" {
  description = "Cordon + drain the node before the upgrade reboot, uncordon after. Requires kubeconfig."
  type        = bool
  default     = true
}
variable "kubeconfig" {
  description = "Raw kubeconfig used to drain/uncordon during upgrades (write-only, not stored in state)."
  type        = string
  default     = null
  sensitive   = true
}
variable "bootstrap" {
  type    = bool
  default = false
}
