Use this helm chart with skip-crds. CRDs first, from their own charts:
- `traefik-crds`: Traefik's CRDs, copied from the traefik chart of the same version (upgrade both together, CRDs first)
- `gateway-api-crds`: Gateway API CRDs (not shipped with the traefik chart since 43), the version Traefik requires

## Several instances

Each instance's Gateway provider must select only its own GatewayClass: `providers.kubernetesGateway.gatewayClass`
(Traefik 3.8+, `labelSelector` is deprecated, both together fail). All Traefik GatewayClasses have the same
`controllerName`, without it every instance serves every class. Chart versions before 43 ignore `gatewayClass`: that
value only together with chart 43+.
`providers.kubernetesCRD.labelSelector` splits IngressRoutes / Middlewares between instances (objects labelled
accordingly), keep it.
