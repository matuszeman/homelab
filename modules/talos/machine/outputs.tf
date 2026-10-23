output "machine_configuration_input" {
  value     = talos_machine_configuration_apply.this.machine_configuration_input
  sensitive = true
}
