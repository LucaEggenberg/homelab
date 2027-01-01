# Adding a Service

This workflow covers deploying a new Kubernetes application, or exposing a non-Kubernetes host via `external-routes` along with TLS and DNS.

## 1. Choose Exposure Pattern

| Pattern | Traefik IngressClass | DNS Managed In | Hostname Convention |
| :--- | :--- | :--- | :--- |
| **Internal only** | `traefik-internal` (`10.10.20.50`) | `tofu/data/hosts.yml` (`kube-internal`) | `<app>.kube.eggenberg.io` (or `<app>.eggenberg.io` via `cnames`) |
| **Public (Internet)** | `traefik-public` (`10.10.20.40`) | Cloudflare DNS (`CNAME` -> `eggenberg.io`) | `<app>.eggenberg.io` |

---

## 2. Create Kubernetes Manifests

### Option A: In-Cluster Application

1. Create `kubernetes/apps/<app>/app.yml` (ArgoCD `Application` manifest). The root `ApplicationSet` watches the git repo, so commiting and pushing this file automatically registers the app.
   - For Helm-based apps, use the multi-source pattern (`chart` + `$values/kubernetes/apps/<app>/helm-values.ym` ref).
   - Include `syncOptions: [CreateNamespace=true]` if the namespace does not exist yet. 
2. Add workload manifests (`deployment.yml` / `helm-values.yml`, `service.yml`, etc.)
3. If the app needs secrets, create and encrypt a `SopsSecret` (`<name>.sops.yml`) see [Secrets Management](./secrets.md).

### Option B: Non-Kubernetes Host

Create a folder under `kubernetes/apps/external-routes/<app>/` containing:
   - `service.yml` (headless-style Service with no selector)
   - `endpoint.yml` (`Endpoints` pointing to the target host IP and port)
   - `certificate.yml` and `ingressroute.yml` (see below)
   - If the target sits outside the DMZ zone, also add an `ALLOW` rule from `kube_ips` in [`tofu/data/firewall_policies.yml`](../../../tofu/data/firewall_policies.yml)

---

## 3. Add TLS Certificate & Traefik IngressRoute

Both internal and public services use Let's Encrypt DNS-01 via `cloudflare-clusterissuer`:

```yaml
# certificate.yml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: <app>-ingressroute-certificate
  namespace: <namespace>
spec:
  secretName: <app>-certificate-secret
  issuerRef:
    name: cloudflare-clusterissuer
    kind: ClusterIssuer
  dnsNames:
    - <fqdn>
```

```yaml
# ingressroute.yml
apiVersion: traefik.io/v1alpha1
kind: IngressRoute
metadata:
  name: <app>-ingressroute
  namespace: <namespace>
  annotations:
    kubernetes.io/ingress.class: traefik-internal # or traefik-public
spec:
  entryPoints:
    - websecure
  routes:
    - match: Host(`<fqdn>`)
      kind: Rule
      services:
        - name: <service-name>
          port: <service-port>
  tls:
    secretName: <app>-certificate-secret
```

---

## 4. Configure DNS

### Internal DNS

Add the entry to [`tofu/data/hosts.yml`](../../../tofu/data/hosts.yml) under `kube-internal`
  - Use `subdomains` for `<app>.kube.eggenberg.io`
  - Use `cnames` for `<app>.eggenberg.io`

Then Apply via OpenTofu:

```sh
cd tofu
tofu plan
tofu apply
```

### Public DNS (Cloudflare)

Head to [Cloudflare](https://dash.cloudflare.com/) and create a `CNAME` record pointing to `eggenberg.io`:
   - **Proxied:** Default for standard web apps.
   - **DNS-only:** Use for high-bandwidth streaming or large uploads to avoid Cloudflare proxy limits.

## 5. Commit & Verify

1. Commit and push to `main` on GitLab.
2. Confirm [ArgoCD](https://argocd.kube.eggenberg.io) picks up and syncs the new application.
3. Verify the certificate reaches `Ready=True`:
   ```sh
   kubectl -n <namespace> get certificate,ingressroute,pods
   ```