# FedOps Lab (Single-Server, Traefik)

This repository is a lab adaptation of [UbuntuNet-Alliance/fedops](https://github.com/UbuntuNet-Alliance/fedops) for running the full eduroam + federated identity tutorial stack on **one Ubuntu 24.04 server** with **Traefik** as the reverse proxy.

**Tested with:** Ubuntu 24.04, SimpleSAMLphp 2.5.x (Composer), Shibboleth SP 3.5.x.

It keeps the original component flow (OpenLDAP, FreeRADIUS, SimpleSAMLphp IdP, Shibboleth SP + EDS) but changes the deployment model so all web services share a single host behind Traefik.

## What Changed vs Upstream

- Single-server lab layout (one VM) instead of separate IdP/SP/RADIUS hosts.
- Traefik terminates TLS and routes web traffic by hostname.
- Apache runs behind Traefik on localhost-only ports (one instance, multiple vhosts).
- Example domain scheme uses `lab.ethernet.edu.et` subdomains (replace `xy` with your university short domain code and `ethernet.edu.et` with your real domain).
- RADIUS/LDAP remain native services (not proxied by Traefik).

## Architecture

| Component | Role | Listen | Public URL / Access |
|---|---|---:|---|
| Traefik | Reverse proxy + TLS (ACME) | 80/tcp, 443/tcp | `https://*.lab.ethernet.edu.et` |
| OpenLDAP | User directory | 389/tcp, 636/tcp | internal (`ldap.lab.ethernet.edu.et` / localhost) |
| FreeRADIUS | eduroam RADIUS (IdP/SP role in lab) | 1812-1813/udp | RADIUS clients / FLRs |
| Apache + SimpleSAMLphp | SAML Identity Provider | 127.0.0.1:8081 | `https://idp-xy.lab.ethernet.edu.et` |
| Apache + Shibboleth SP + EDS | SAML Service Provider + Discovery | 127.0.0.1:8082 | `https://sp-xy.lab.ethernet.edu.et` |

> RADIUS (UDP) and LDAP are not HTTP and are not routed through Traefik.

## Prerequisites

- Ubuntu 24.04 LTS server (public IP recommended for Let's Encrypt).
- DNS mapped to the Traefik server public IP:
  - `lab.ethernet.edu.et` -> Traefik public IP
  - `*.lab.ethernet.edu.et` -> Traefik public IP (covers `idp-xy.lab.ethernet.edu.et`, `sp-xy.lab.ethernet.edu.et`, etc.)
- Ports open: `80/tcp`, `443/tcp`, `1812/udp`, `1813/udp` (and `389/tcp` only if you need remote LDAP access).
- Docker + Docker Compose plugin (for Traefik).
- Root/sudo access.

## Lab Variables (replace everywhere)

| Variable | Example | Notes |
|---|---|---|
| `BASE_DOMAIN` | `lab.ethernet.edu.et` | Your lab domain |
| `IDP_FQDN` | `idp-xy.lab.ethernet.edu.et` | IdP hostname (`xy` = university short domain code) |
| `SP_FQDN` | `sp-xy.lab.ethernet.edu.et` | SP hostname (`xy` = university short domain code) |
| `ORG_DOMAIN` | `ethernet.edu.et` | Institutional/realm domain |
| `LDAP_DN` | `dc=ethernet,dc=edu,dc=et` | Derived from `ORG_DOMAIN` |
| `SERVER_IP` | `203.0.113.10` | Server public IP |
| `ACME_EMAIL` | `admin@ethernet.edu.et` | Let's Encrypt contact |

## Setup Order

1. [OpenLDAP directory](ldap/openldap.md)
2. [FreeRADIUS for eduroam](eduroam/freeradius-eduroam.md)
3. [SimpleSAMLphp IdP](federation/simplesamlphp-idp.md)
4. [Shibboleth SP + Embedded Discovery Service](federation/shibboleth-sp-eds.md)

## Notes

- This is a **lab** guide. Secrets/certs/passwords shown as placeholders must be changed.
- The original UbuntuNet-Alliance/fedops workshop material targets a multi-VM workshop; this repo focuses on a compact single-server deployment.
- For production eduroam/SAML federation, use proper certificates, hardened secrets, firewalling, and your NREN/federation operating procedures.

## Troubleshooting

- **SSP ignores the custom config:** ensure the IdP Apache vhost sets `SIMPLESAMLPHP_CONFIG_DIR` to `/var/simplesamlphp/config`.
- **SSP cache errors:** ensure `/var/simplesamlphp/cache` exists and is writable by `www-data`.
- **LDAP authsource/module errors:** install `simplesamlphp/simplesamlphp-module-ldap` with Composer and set `'ldap' => true` in `module.enable`.
- **SSP 2.x rejects SP metadata:** define `AssertionConsumerService` and `SingleLogoutService` as arrays of endpoint records, not scalar URL strings.
- **Shibboleth drops scoped attributes:** publish the IdP's scope (for example, `ethernet.edu.et`) in its hosted metadata.
