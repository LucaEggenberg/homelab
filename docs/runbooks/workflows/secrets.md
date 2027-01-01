# Secrets Management (SOPS + `age`)

All encrypted files across NixOS, Kubernetes, and OpenTofu are governed by [`.sops.yaml`](../../../.sops.yaml).

Master private keys are generated as **ED25519 SSH keys** in 1Password and converted to `age` keys with `ssh-to-age`.

---

## 1. Prerequisites

Point SOPS at your personal `u-luca` age private key:

```sh
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
```

If you need to derive it from your 1Password SSH key:

```sh
nix-shell -p ssh-to-age --run 'ssh-to-age -private-key -i /path/to/u-luca_ed25519 > ~/.config/sops/age/keys.txt'
chmod 600 ~/.config/sops/age/keys.txt
```

---

## 2. Creating or Editing a Secret

Run `sops` from the **repository root** so it picks up `.sops.yaml` creation rules automatically.

### NixOS (`nixos/secrets/<domain>/*.yaml|env`)

```sh
sops nixos/secrets/<domain>/<file>
```
Files under `nixos/secrets/<domain>/` are automatically encrypted for `u-luca` plus the domain's group or service key defined in `.sops.yaml`.

### OpenTofu (`tofu/secrets.sops.env`)

```sh
sops tofu/secrets.sops.env
```
Encrypted for `u-luca` and `s-gitlab-runner`. Changes take effect automatically in your shell via `tofu/.envrc` (`watch_file secrets.sops.env`).

### Kubernetes (`kubernetes/**/*.sops.yml`)

The `.sops.yaml` rule encrypts **only `data` and `stringData`** (`encrypted_regex: ^(data|stringData)$`) for `u-luca` and `s-sops-operator`.

Create a `SopsSecret` manifest first, then encrypt it in-place:

```yaml
# kubernetes/apps/<app>/<name>-secrets.sops.yml
apiVersion: [isindir.github.com/v1alpha3](https://isindir.github.com/v1alpha3)
kind: SopsSecret
metadata:
  name: <secret-name>
  namespace: <namespace>
spec:
  secretTemplates:
    - name: <secret-name>
      type: Opaque
      stringData:
        MY_KEY: "super-secret-value"
```

```sh
sops -e -i kubernetes/apps/<app>/<name>-secrets.sops.yml
```

To edit an existing Kubernetes secret later:
```sh
sops kubernetes/apps/<app>/<name>-secrets.sops.yml
```

---

## 3. Adding a New User, Service, or Group Key

1. Generate the key in 1Password: Create a new Ed25519 SSH key (e.g., `s-<service>` or `g-<group>`).

2. Derive the `age` public and private keys:
   ```sh
   # Public key (for .sops.yaml)
   nix-shell -p ssh-to-age --run 'ssh-to-age -i /path/to/key.pub'

   # Private key (for host/cluster deployment)
   nix-shell -p ssh-to-age --run 'ssh-to-age -private-key -i /path/to/key > /tmp/new-key.txt'
   ```

3. Register in `.sops.yaml`: Add the anchor under `keys:` (`u-*` for users, `s-*` for services, `g-*` for groups) and add it to the matching `creation_rules:` block(s).

4. Re-encrypt affected secret files:
   ```sh
   # Single file
   sops updatekeys nixos/secrets/<domain>/<file>

   # All files under a directory
   find nixos/secrets/<domain> -type f \(-name '*.yaml' -o -name '*.env'\) -exec sops updatekeys -y {} +
   ```

5. Distribute the private key (see Section 4 below) and remove `/tmp/new-key.txt` when done.

---

## 4. Distributing Keys to Hosts & Cluster

### NixOS Hosts (`/var/lib/sops/keys.txt`)

All NixOS hosts read age private keys from `/var/lib/sops/keys.txt` (multiple keys can be appended, one per line):

```sh
ssh luca@<host> 'sudo mkdir -pv /var/lib/sops && sudo chmod 700 /var/lib/sops'
cat /tmp/new-key.txt | ssh luca@<host> 'sudo tee -a /var/lib/sops/keys.txt >/dev/null && sudo chmod 600 /var/lib/sops/keys.txt'
rm -f /tmp/new-key.txt
```

### Kubernetes (`sops-secrets-operator`)

The operator reads `s-sops-operator` from the `sops-age-key` secret in the `sops` namespace (`/etc/sops-age/keys.txt`):

```sh
kubectl create namespace sops --dry-run=client -o yaml | kubectl apply -f -

kubectl create secret generic sops-age-key \
  --namespace sops \
  --from-file=keys.txt=/tmp/s-sops-operator.txt \
  --dry-run=client -o yaml | kubectl apply -f -

rm -f /tmp/s-sops-operator.txt
```

Restart the operator if you rotated an existing key:

```sh
kubectl -n sops rollout restart deployment/sops-secrets-operator
```