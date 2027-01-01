# Home Assistant

Home Assistant runs as **Home Assistant OS (HAOS)** on a dedicated Pi 4 (`10.10.30.10`) on the `IOT` VLAN.

## Access & Exposure

- Internal: [`http://10.10.30.10:8123`](http://10.10.30.10:8123)
- External: [`https://homeassistant.eggenberg.io`](https://homeassistant.eggenberg.io)
  - Proxied through Cloudflare -> UDM Pro (`80`/`443`) -> `traefik-public` -> `external-routes` (kubernetes) -> `10.10.30.10`
  - `configs/homeassistant/configuration.yaml` trusts `10.10.20.0/24` (kubernetes `vip`) under `http.trusted_proxies` so forwarded client headers from the cluster are accepted.

---

## Repository Configuration (`configs/homeassistant/`)

- **Dashboards (Placeholder):** Lovelace is configured in `yaml` mode with custom HACS cards (`lovelace_resources.yaml`). The files under `configs/homeassistant/dashboards/` are currently **placeholders** and do not reflect a finished smart-home UI yet.
- **CI/CD (TODO):** `.gitlab/ci/homeassistant-ci.yml` and `homeassistant-cd.yml` are legacy pipelines and currently non-functional.

---

## Backups

**TBD**

---

## Planned Network Isolation

The `IOT` VLAN currently resides in the **`Internal`** firewall zone, so local discovery works smoothly with existing proprietary smart-home apps. Once Home Assistant dashboards and automations are in a usable state, `IOT` will be moved out of `Internal` into an isolated zone with explicit allow rules only where needed.