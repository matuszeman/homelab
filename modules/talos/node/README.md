# talos/node

Applies a rendered machine configuration (from `../machine-config`) to one node, keeps its Talos OS
version in sync and optionally bootstraps etcd. Uses `talos_machine` (talos provider ≥ 0.12), and
replaces `../machine` (`talos_machine_configuration_apply`, config only).

```hcl
module "machine-applies" {
  for_each = local.nodes
  source   = "../../modules/talos/node"

  cluster_config              = local.cluster_config
  ip                          = each.value.ip
  machine_configuration_input = module.machine-configs[each.key].machine_configuration
  image                       = each.value.talos_image.installer   # null = OS version not managed
  kubeconfig                  = module.kubeconfig.config           # for drain/uncordon (write-only)
  bootstrap                   = each.value.bootstrap
}
```

## Behaviour (provider v0.12.0)

| Operation       | What happens                                                                                                                                           |
|-----------------|--------------------------------------------------------------------------------------------------------------------------------------------------------|
| Create          | Applies the config (`AUTO`: reboots only if the change needs it). Upgrades only if the running version or Image Factory schematic differs from `image` |
| Refresh         | Reads the running version and config hash. Drift shows up as a change                                                                                  |
| `image` changed | Pull and install the image, cordon and drain (`drain_on_upgrade`), reboot, wait, uncordon, then apply the config                                       |
| Config changed  | Applies the config (`AUTO`)                                                                                                                            |
| Destroy         | No-op on the node (this module sets no `on_destroy.reset`)                                                                                             |

Upgrade **one node per apply** (`-target='module.machine-applies["<key>"]'`). Changing `image` for
several nodes in one apply upgrades them in parallel.

After a manual `talosctl rollback`, set `image` back to the running version before the next apply,
or the node gets upgraded again.

## Migrating from `../machine`

The node isn't touched: the new resource applies the same config and finds the version already
matches. Drop the old resource from state only:

```hcl
removed {
  from = module.machine-applies.talos_machine_configuration_apply.this
  lifecycle {
    destroy = false
  }
}
```

`talos_machine_bootstrap.this` keeps its address, so it needs no `moved` block.
