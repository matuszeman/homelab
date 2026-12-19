# gateway-api-crds

Gateway API CRDs, standard channel: the upstream release manifest `standard-install.yaml`
(`https://github.com/kubernetes-sigs/gateway-api/releases`), copied unchanged to
[helm/templates/standard-install.yaml](helm/templates/standard-install.yaml). No values.

It also contains upstream's ValidatingAdmissionPolicy `safe-upgrades.gateway.networking.k8s.io` (cluster-wide): refuses
Gateway API CRDs older than the installed bundle and experimental CRDs over standard ones.

Deploy with server-side apply (the CRDs are too big for client-side apply). Deleting a CRD deletes all its objects
(every Gateway and route): with ArgoCD, set the app's sync options `Prune=false` and `Delete=false`.

## Upgrading

1. Read the release notes of every version between the current and the target: removed or no longer served API
   versions (`spec.versions[].served`), storage version changes (objects stored in the old version need migrating),
   and the versions the gateway controllers (e.g. Traefik) require.
2. Compare the served and storage versions of the new manifest with the cluster's CRDs
   (`kubectl get crd <name> -o jsonpath='{.spec.versions}'`, `.status.storedVersions`).
3. Replace `helm/templates/standard-install.yaml` with the release's `standard-install.yaml`, check it has no `{{`
   (Helm would evaluate it). In `helm/Chart.yaml` set `version` and `appVersion` to the bundle version (the chart only
   holds the copied manifest, its version says which).
4. `helm lint helm && helm template helm`
