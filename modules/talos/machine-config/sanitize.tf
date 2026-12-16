# Sanitized rendering of the machine configuration.
#
# The full config (data.talos_machine_configuration.this, sensitive) is applied
# to nodes as-is. This produces an identical structure with secret material
# redacted so it can be written to files and committed/diffed.
#
# The rendered config is a multi-document YAML stream (machine/cluster config
# plus extra single-resource docs). Rather than fight HCL's single-document
# yamldecode and lack of recursion, redaction is delegated to yq via a
# data.external program (see sanitize.sh), which handles multi-doc, arbitrary
# depth, and wildcards (per-host registry auth). The config is passed in-memory
# via the query (stdin) — no temp files are written.

data "external" "sanitized" {
  program = ["bash", "${path.module}/sanitize.sh"]
  query = {
    config = data.talos_machine_configuration.this.machine_configuration
  }
}

locals {
  machine_configuration_sanitized = data.external.sanitized.result.sanitized
}

# Optionally write the sanitized config to a file so callers don't need their
# own local_file resource. Enabled by setting var.sanitized_config_path.
resource "local_file" "sanitized" {
  count    = var.sanitized_config_path == null ? 0 : 1
  content  = local.machine_configuration_sanitized
  filename = var.sanitized_config_path
}
