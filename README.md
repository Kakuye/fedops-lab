# FedOps Lab (Separate Traefik Proxy)

This repository is a lab adaptation of [UbuntuNet-Alliance/fedops](https://github.com/UbuntuNet-Alliance/fedops) for running the eduroam + federated identity services on an Ubuntu 24.04 backend server, with **Traefik on a separate server** as the reverse proxy.

**Tested with:** Ubuntu 24.04, SimpleSAMLphp 2.5.x (Composer), Shibboleth SP 3.5.x.

The backend runs OpenLDAP, FreeRADIUS, SimpleSAMLphp IdP, Shibboleth SP, and EDS. Apache serves the IdP and SP on private-network ports; the separate Traefik server terminates public TLS and forwards requests to them.

## What Changed vs Upstream

- Backend lab services run on one VM; Traefik runs on a separate VM.
- Traefik terminates TLS and routes web traffic by hostname to the backend's private IP.
- Apache listens on the backend's private interface on ports 8081 and 8082; firewall access to these ports is restricted to the Traefik server.
- Example domain scheme uses `lab.ethernet.edu.et` subdomains (replace `xy` with your university short domain code and `ethernet.edu.et` with your real domain).
- RADIUS/LDAP remain native services (not proxied by Traefik).

## Architecture

| Component | Role | Listen | Public URL / Access |
|---|---|---:|---|
| Traefik (separate server) | Reverse proxy + TLS (ACME) | 80/tcp, 443/tcp | `https://*.lab.ethernet.edu.et` |
| OpenLDAP (backend) | User directory | 389/tcp, 636/tcp | internal (`ldap.lab.ethernet.edu.et` / localhost) |
| FreeRADIUS (backend) | eduroam RADIUS (IdP/SP role in lab) | 1812-1813/udp | RADIUS clients / FLRs |
| Apache + SimpleSAMLphp (backend) | SAML Identity Provider | `<BACKEND_PRIVATE_IP>:8081` | `https://idp-xy.lab.ethernet.edu.et` |
| Apache + Shibboleth SP + EDS (backend) | SAML Service Provider + Discovery | `<BACKEND_PRIVATE_IP>:8082` | `https://sp-xy.lab.ethernet.edu.et` |

> RADIUS (UDP) and LDAP are not HTTP and are not routed through Traefik.

## Prerequisites

- Ubuntu 24.04 LTS server (public IP recommended for Let's Encrypt).
- A separate Traefik server configured with a private network route to the backend server.
- Stable private IP addresses for both servers. In the examples, `10.0.0.10` is Traefik and `10.0.0.20` is the backend; replace these with your actual addresses.
- DNS mapped to the Traefik server public IP:
  - `lab.ethernet.edu.et` -> Traefik public IP
  - `*.lab.ethernet.edu.et` -> Traefik public IP (covers `idp-xy.lab.ethernet.edu.et`, `sp-xy.lab.ethernet.edu.et`, etc.)
- On Traefik: public `80/tcp` and `443/tcp`; on the backend, allow `8081/tcp` and `8082/tcp` only from the Traefik server's private IP. Also allow `1812/udp` and `1813/udp` for RADIUS clients, and `389/tcp` only if remote LDAP access is required.
- Root/sudo access.

## Lab Variables (replace everywhere)

| Variable | Example | Notes |
|---|---|---|
| `BASE_DOMAIN` | `lab.ethernet.edu.et` | Your lab domain |
| `IDP_FQDN` | `idp-xy.lab.ethernet.edu.et` | IdP hostname (`xy` = university short domain code) |
| `SP_FQDN` | `sp-xy.lab.ethernet.edu.et` | SP hostname (`xy` = university short domain code) |
| `ORG_DOMAIN` | `ethernet.edu.et` | Institutional/realm domain |
| `LDAP_DN` | `dc=ethernet,dc=edu,dc=et` | Derived from `ORG_DOMAIN` |
| `TRAEFIK_PUBLIC_IP` | `203.0.113.10` | Public IP used by DNS and Let's Encrypt |
| `TRAEFIK_PRIVATE_IP` | `10.0.0.10` | Private IP of the separate Traefik server |
| `BACKEND_PRIVATE_IP` | `10.0.0.20` | Private IP of the backend; Apache binds here and Traefik forwards here |
| `ACME_EMAIL` | `admin@ethernet.edu.et` | Let's Encrypt contact |

## Setup Order

1. [OpenLDAP directory](ldap/openldap.md)
2. [FreeRADIUS for eduroam](eduroam/freeradius-eduroam.md)
3. [SimpleSAMLphp IdP](federation/simplesamlphp-idp.md)
4. [Shibboleth SP + Embedded Discovery Service](federation/shibboleth-sp-eds.md)

## Notes

- This is a **lab** guide. Secrets/certs/passwords shown as placeholders must be changed.
- The original UbuntuNet-Alliance/fedops workshop material targets a multi-VM workshop; this repo keeps the identity and eduroam services together while placing Traefik on its own server.
- For production eduroam/SAML federation, use proper certificates, hardened secrets, firewalling, and your NREN/federation operating procedures.

## Troubleshooting

- **SSP ignores the custom config:** ensure the IdP Apache vhost sets `SIMPLESAMLPHP_CONFIG_DIR` to `/var/simplesamlphp/config`.
- **SSP cache errors:** ensure `/var/simplesamlphp/cache` exists and is writable by `www-data`.
- **LDAP authsource/module errors:** install `simplesamlphp/simplesamlphp-module-ldap` with Composer and set `'ldap' => true` in `module.enable`.
- **SSP 2.x rejects SP metadata:** define `AssertionConsumerService` and `SingleLogoutService` as arrays of endpoint records, not scalar URL strings.
- **Shibboleth drops scoped attributes:** publish the IdP's scope (for example, `ethernet.edu.et`) in its hosted metadata.
