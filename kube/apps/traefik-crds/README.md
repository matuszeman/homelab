# traefik-crds

Traefik's CRDs (`traefik.io`: IngressRoute, Middleware, TLSOption, ...), copied unchanged from the `crds/` folder of
the traefik chart (`https://traefik.github.io/charts`) to `helm/templates/`. No values.

- Not the Traefik Hub CRDs (`hub.traefik.io_*`), not the Gateway API CRDs (chart `gateway-api-crds`).
- Replaces the upstream `traefik-crds` chart, deprecated since traefik chart v38 (last release 1.18.0).
- Deploy with server-side apply. Deleting a CRD deletes all its objects: with ArgoCD, set the app's sync options
  `Prune=false` and `Delete=false`.

## Upgrading

Together with the traefik chart (`kube/apps/traefik`), CRDs first: apply them before the new Traefik.

1. Read the traefik chart's upgrade notes ("CRD update") and Traefik's migration guide.
2. Copy the CRDs of the new chart version:
   ```shell
   helm pull traefik --repo https://traefik.github.io/charts --version <version> --untar -d /tmp/traefik-<version>
   cp /tmp/traefik-<version>/traefik/crds/traefik.io_*.yaml helm/templates/
   grep -l '{{' helm/templates/*.yaml   # must print nothing: Helm would evaluate it
   ```
3. Compare with the cluster's CRDs: served and storage versions unchanged, no field removed (objects using it would
   fail validation on their next update).
4. In `helm/Chart.yaml` set `version` to the traefik chart version (the chart only holds copied files, its version
   says where they're from) and `appVersion` to its Traefik version. `helm unittest -u helm`, review the snapshot diff.
