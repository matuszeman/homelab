variable "cluster_config" {}
variable "config_path" {}

variable "nodes" {
  description = <<-EOT
    Default node targets written into the talosconfig context. When set, node-scoped
    talosctl commands (etcd members, shutdown, ...) work without an explicit -n flag.
    Use node DNS names/IPs that match the nodes' certSANs. Default empty = no nodes
    (endpoints-only config).
  EOT
  type        = list(string)
  default     = []
}