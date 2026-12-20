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

## Hardening defaults (values.yaml)

- `api.insecure: false`: no unauthenticated API/dashboard on the `traefik` entrypoint (:8080).
- `global.aliasHeadersStrategy: delete`: request headers aliasing another header's name (`X_Auth_User`) are dropped.
- `providers.kubernetesCRD.safeNaming: true`: collision-safe names for routers / middlewares / services from
  IngressRoute etc. (not the legacy names: router names in metrics change).
- Security headers on every `websecure` router (Gateway API routes and IngressRoutes): middleware
  `security-headers@file` (file provider, platform-owned): HSTS `max-age` 1 year without `includeSubDomains` /
  `preload`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`. Not framing / CSP
  headers (per app). An instance can drop it with `ports.websecure.http.middlewares: []`.
- `core.strictHTTPServersTransport: true`: invalid ServersTransports are rejected, not silently corrected.
- `providers.kubernetesCRD`: `allowCrossNamespace: false`, `allowExternalNameServices: false` (defaults, explicit),
  `crossProviderNamespaces: [""]` (no references to other providers' objects). Per instance:
  `defaultTLSResourcesNamespace: <release namespace>` (only there a TLSOption / TLSStore `default` sets the instance's
  TLS defaults; the chart doesn't template it).
- `ports.{web,websecure}.http.encodedCharacters`: all options explicit. Blocked: `%00`, `%5C` (no legitimate URL uses
  them). Allowed, Traefik's default: `%3B`, `%2F`, `%25`, `%3F`, `%23` (data in path segments, e.g. ArgoCD's API). For
  path-based access rules tighten per route (EncodedCharacters middleware).
