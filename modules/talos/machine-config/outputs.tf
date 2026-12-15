output "machine_configuration" {
  value     = data.talos_machine_configuration.this.machine_configuration
  sensitive = true
}

# Same config as machine_configuration but with secret material redacted,
# suitable for writing to committable files and diffing. See sanitize.tf.
output "machine_configuration_sanitized" {
  value = local.machine_configuration_sanitized
}
