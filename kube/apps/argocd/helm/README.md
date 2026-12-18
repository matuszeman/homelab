# ArgoCD Helm Chart

Umbrella chart deploying the upstream `argo-cd` Helm chart (via the `app` alias)
together with the `idp-app` config and gateway subcharts.

| Dependency | Alias | Version |
|------------|-------|---------|
| argo-cd    | app   | see [`Chart.yaml`](Chart.yaml) |

The `argo-cd` subchart version is kept in sync with
`kube/apps/argocd/terraform/deploy-bootstrap/variables.tf` — update both together.

## Project `default`

ArgoCD's built-in project `default` may deploy anything anywhere. The chart manages it, so that changes made in
the UI or CLI don't stay. Only apps in ArgoCD's own namespace may use it, unless listed:

```yaml
defaultProject:
  sourceNamespaces: [platform-apps]
```

With sync impersonation on (`configs.cm."application.sync.impersonation.enabled"`), every project needs a
ServiceAccount for its destinations, including `default`:

```yaml
defaultProject:
  destinationServiceAccounts:
    - server: https://kubernetes.default.svc
      namespace: "*"
      defaultServiceAccount: platform-apps:argocd-deployer
```

## Upgrading ArgoCD

Upstream upgrade reference:
https://argo-cd.readthedocs.io/en/stable/operator-manual/upgrading/overview/

> **Before bumping the chart / ArgoCD version you MUST check for compatibility
> issues and prepare a step-by-step upgrade plan.** Do not blindly bump the
> version number.

Follow this process for every version change:

1. **Identify the version path.** Note the current ArgoCD app version and the
   target version. Determine whether the change is a patch, minor, or major
   release.

2. **Read the breaking changes / upgrade notes** for every intermediate version
   between current and target — not just the target. The upstream docs publish
   per-version upgrade guides (v1.0 … v3.x). Do **not** skip minor versions
   without reading each one's notes.

   - **Patch releases** (`x.y.Z`): generally safe, no special steps.
   - **Minor releases** (`x.Y.z`): may require workarounds or config/manifest
     changes. Review the notes for each minor version you pass through.
   - **Major releases** (`X.y.z`): backward-incompatible changes. Take a backup
     per the upstream disaster-recovery guide before upgrading.

3. **Check chart compatibility.** Confirm the target `argo-cd` Helm chart version
   maps to the intended ArgoCD app version, and that the chart's values schema
   (any keys we override in `values*.yaml`) hasn't changed. Apply the full
   manifest/values set — even image-only bumps can carry important parameter
   changes.

4. **Prepare a written step-by-step plan** covering, in order: the version steps
   to take, any required config/values migrations, backup steps for major
   upgrades, how to apply, and how to verify (app health/sync after the upgrade).

5. **Keep versions in sync.** Update both this chart's `Chart.yaml` and
   `kube/apps/argocd/terraform/deploy-bootstrap/variables.tf`.
