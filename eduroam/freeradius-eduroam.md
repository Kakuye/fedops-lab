# Install & Configure FreeRADIUS for eduroam (Ubuntu 24.04, Single Server)

This adapts the upstream fedops FreeRADIUS guide for a **single-server lab** where OpenLDAP runs on the same host. Traefik is **not** used for RADIUS (RADIUS uses UDP 1812/1813).

## 1. Prerequisites

- Ubuntu 24.04 LTS
- OpenLDAP installed and reachable on `127.0.0.1` (see [../ldap/openldap.md](../ldap/openldap.md))
- Ports open (as needed): `1812/udp`, `1813/udp` (from your AP/controller/FLR)
- Realm: `ethernet.edu.et` (replace with your `ORG_DOMAIN`)

Lab values (replace):

| Name | Value |
|---|---|
| `ORG_DOMAIN` | `ethernet.edu.et` |
| `LDAP_DN` | `dc=ethernet,dc=edu,dc=et` |
| `LDAP_BIND_DN` | `cn=idpuser,ou=system,dc=ethernet,dc=edu,dc=et` |
| `TEST_USER` | `testuser@ethernet.edu.et` |

## 2. Install FreeRADIUS (NetworkRADIUS 3.2 packages)

```bash
sudo apt update
sudo apt install -y curl gnupg build-essential libssl-dev libnl-3-dev libnl-genl-3-dev

sudo install -d -o root -g root -m 0755 /etc/apt/keyrings
curl -s 'https://packages.inkbridgenetworks.com/pgp/packages.networkradius.com.asc' | \
  sudo tee /etc/apt/keyrings/packages.networkradius.com.asc > /dev/null

printf 'Package: /freeradius/\nPin: origin "packages.inkbridgenetworks.com"\nPin-Priority: 999\n' | \
  sudo tee /etc/apt/preferences.d/networkradius > /dev/null

echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/packages.networkradius.com.asc] http://packages.inkbridgenetworks.com/freeradius-3.2/ubuntu/noble noble main" | \
  sudo tee /etc/apt/sources.list.d/inkbridge.list > /dev/null

sudo apt update
sudo apt install -y freeradius freeradius-utils freeradius-ldap
```

Stop the service (we'll use debug mode while configuring):

```bash
sudo systemctl stop freeradius
freeradius -v
```

Config path on this package: `/etc/freeradius/`.

## 3. Local auth smoke test (files module)

Add a temporary test user (replace realm):

```bash
sudo sed -i '1i testuser@ethernet.edu.et Cleartext-Password := "Test1234"' /etc/freeradius/mods-config/files/authorize
```

Set default EAP type to PEAP (top-level `default_eap_type` in `mods-enabled/eap`):

```bash
sudo sed -i '0,/default_eap_type = md5/s//default_eap_type = peap/' /etc/freeradius/mods-enabled/eap
```

Run in debug mode:

```bash
sudo freeradius -X
```

In another terminal:

```bash
radtest testuser@ethernet.edu.et Test1234 127.0.0.1 0 testing123
```

Expect `Access-Accept`. Stop debug mode (`Ctrl+C`) after testing.

## 4. Configure eduroam virtual server

Remove default enabled sites and install the lab configs:

```bash
sudo rm -f /etc/freeradius/sites-enabled/*
sudo cp /opt/fedops/eduroam/eduroam /etc/freeradius/sites-available/eduroam
sudo cp /opt/fedops/eduroam/eduroam-inner-tunnel /etc/freeradius/sites-available/eduroam-inner-tunnel
sudo ln -s /etc/freeradius/sites-available/eduroam /etc/freeradius/sites-enabled/eduroam
sudo ln -s /etc/freeradius/sites-available/eduroam-inner-tunnel /etc/freeradius/sites-enabled/eduroam-inner-tunnel
```

(If you are not using `/opt/fedops`, copy from this repo's `eduroam/` directory.)

Edit `/etc/freeradius/sites-available/eduroam` and set your realm:

```text
Operator-Name := "1ethernet.edu.et"
```

## 5. Configure LDAP module

Enable and edit the LDAP module:

```bash
sudo ln -s /etc/freeradius/mods-available/ldap /etc/freeradius/mods-enabled/ldap
sudo nano /etc/freeradius/mods-enabled/ldap
```

Minimum settings for this lab (replace values):

```conf
ldap {
    server = '127.0.0.1'
    port = 389
    identity = 'cn=idpuser,ou=system,dc=ethernet,dc=edu,dc=et'
    password = '<IDPUSER-PASSWORD>'
    base_dn = 'dc=ethernet,dc=edu,dc=et'

    user {
        base_dn = "${..base_dn}"
        filter = "(uid=%{%{Stripped-User-Name}:-%{User-Name}})"
    }

    # For PEAP/MSCHAPv2 in lab, allow reading password hash if you store NT/cleartext-compatible attrs.
    # For production prefer EAP-TTLS/PAP with LDAP bind or proper hash strategy.
}
```

Restart/check permissions as needed. For PEAP-MSCHAPv2 to work with LDAP, the LDAP entry must expose a compatible credential (e.g. `userPassword` cleartext in lab, or `ntPassword`/`sambaNTPassword` mapping). In many labs, PAP/TTLS-PAP is simpler; see "Testing" below.

## 6. Clients (APs / local tests)

Edit `/etc/freeradius/clients.conf` (or copy the template from this repo). Keep localhost for testing and add your AP/controller/FLR:

```conf
client localhost {
    ipaddr = 127.0.0.1
    secret = testing123
}

client campus-ap {
    ipaddr = <AP-OR-CONTROLLER-IP>
    secret = <STRONG-SHARED-SECRET>
    require_message_authenticator = yes
    nastype = other
    virtual_server = eduroam
}
```

For federation, add FLR clients (see `eduroam/clients.conf` template).

## 7. Proxying to federation (optional)

If your NREN/federation gives you FLR servers, configure `/etc/freeradius/proxy.conf` using `eduroam/proxy.conf` as a template. Replace:

- `DEFAULT` realm pool to your FLR home servers
- FLR IPs and shared secret

For a single isolated lab server, you can skip proxying and only test local realm authentication.

## 8. Start and test

```bash
sudo freeradius -X
```

### PAP test (local)

```bash
radtest testuser@ethernet.edu.et '<TESTUSER-PASSWORD>' 127.0.0.1 0 testing123
```

### EAP-PEAP test (recommended for eduroam)

Use `eapol_test` (from wpa_supplicant build tools) or `rad_eap_test`:

```bash
# example (requires eapol_test config file)
eapol_test -c peap-mschapv2.conf -s testing123
```

A minimal `peap-mschapv2.conf`:

```conf
network={
    ssid="eduroam"
    key_mgmt=WPA-EAP
    eap=PEAP
    identity="testuser@ethernet.edu.et"
    anonymous_identity="anonymous@ethernet.edu.et"
    password="<TESTUSER-PASSWORD>"
    phase2="auth=MSCHAPV2"
    ca_cert="/etc/freeradius/certs/ca.pem"
}
```

> The default FreeRADIUS test certs are lab-only. Real eduroam requires a proper server certificate and client trust configuration.

## 9. Run as service

Once tests pass:

```bash
sudo systemctl enable --now freeradius
sudo systemctl status freeradius
```

## Files in this folder

- `eduroam` - eduroam virtual server (outer)
- `eduroam-inner-tunnel` - inner tunnel virtual server
- `clients.conf` - sample clients
- `proxy.conf` - sample proxy/federation routing
