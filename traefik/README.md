# Traefik Reverse Proxy (Single-Server Lab)

Traefik handles TLS (Let's Encrypt) and routes HTTPS traffic to the local Apache vhosts used by the IdP and SP.

## 1. Prepare

```bash
sudo apt update
sudo apt install -y docker.io docker-compose-plugin
sudo systemctl enable --now docker
```

Clone/copy this repo to your server (example: `/opt/fedops`) and edit:

- `traefik/docker-compose.yml` (`certificatesresolvers.le.acme.email`)
- `traefik/dynamic/services.yml` (hostnames if not using `lab.ethernet.edu.et`)

Create the ACME storage file:

```bash
cd /opt/fedops/traefik
mkdir -p letsencrypt
touch letsencrypt/acme.json
chmod 600 letsencrypt/acme.json
```

## 2. DNS

Point these records to the server IP:

- `idp-xy.lab.ethernet.edu.et`
- `sp-xy.lab.ethernet.edu.et`
- `traefik.lab.ethernet.edu.et` (optional dashboard)

Replace `xy` with your university short domain code.

## 3. Start Traefik

```bash
cd /opt/fedops/traefik
docker compose up -d
docker compose logs -f traefik
```

## 4. How routing works

- `idp-xy.lab.ethernet.edu.et` -> `http://127.0.0.1:8081` (Apache SimpleSAMLphp vhost)
- `sp-xy.lab.ethernet.edu.et` -> `http://127.0.0.1:8082` (Apache Shibboleth SP vhost)

Apache must listen only on localhost for these ports (see federation docs). Traefik owns ports 80/443.

## 5. Dashboard (optional)

The dashboard is enabled but bound to `127.0.0.1:8080` by the compose file. Access via SSH tunnel:

```bash
ssh -L 8080:127.0.0.1:8080 user@your-server
# then open http://localhost:8080/dashboard/
```

Or expose it behind Traefik with auth (recommended) by adding a secured router.

## 6. Notes for this lab

- LDAP and FreeRADIUS are not routed through Traefik.
- If Let's Encrypt fails, confirm ports 80/443 are reachable and DNS is correct.
- For local/offline labs, replace the `le` resolver with self-signed TLS certificates in Traefik dynamic config.
