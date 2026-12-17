# Install and Configure OpenLDAP (Ubuntu 24.04 LTS)

This guide installs OpenLDAP on the same server used by the rest of the FedOps lab stack. It is based on the upstream UbuntuNet-Alliance fedops LDAP guide, adapted for a single-server lab.

## 1. Requirements / Lab Notes

- OS: Ubuntu 24.04 LTS
- Base domain (institutional/realm domain): `ethernet.edu.et` (replace)
- LDAP DN: `dc=ethernet,dc=edu,dc=et` (replace)
- LDAP host (this server): `localhost` / `ldap.lab.ethernet.edu.et` (optional DNS)
- Use strong passwords in real deployments (placeholders below are for lab only).

Helpful utility: [`domain2dn.sh`](./domain2dn.sh)

## 2. Prepare the host

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y vim debconf-utils slapd ldap-utils ldapscripts rsyslog openssl
```

If LDAP should only be used locally (recommended for this single-server lab), keep firewall closed for 389/636 externally.

## 3. Set local hostname (optional but recommended)

If you want a local LDAP FQDN:

```bash
echo "127.0.1.1 ldap.lab.ethernet.edu.et ldap" | sudo tee -a /etc/hosts
sudo hostnamectl set-hostname ldap
```

## 4. Install/seed slapd (debconf)

Create `/root/debconf-slapd.conf` (replace values):

```bash
slapd slapd/password1 password <LDAP-ADMIN-PASSWORD>
slapd slapd/password2 password <LDAP-ADMIN-PASSWORD>
slapd slapd/move_old_database boolean true
slapd slapd/domain string ethernet.edu.et
slapd shared/organization string Example Org
slapd slapd/no_configuration boolean false
slapd slapd/purge_database boolean false
slapd slapd/allow_ldap_v2 boolean false
slapd slapd/backend select MDB
```

Apply and reconfigure:

```bash
sudo cat /root/debconf-slapd.conf | sudo debconf-set-selections
sudo DEBIAN_FRONTEND=noninteractive dpkg-reconfigure slapd
```

## 5. Create a local TLS certificate (lab)

For a single-server lab, a self-signed cert is enough (or use your internal CA). Replace the FQDN if needed.

```bash
sudo openssl req -newkey rsa:4096 -x509 -nodes \
  -out /etc/ldap/ldap.lab.ethernet.edu.et.crt \
  -keyout /etc/ldap/ldap.lab.ethernet.edu.et.key \
  -days 1095 -subj "/CN=ldap.lab.ethernet.edu.et"
sudo chown openldap:openldap /etc/ldap/ldap.lab.ethernet.edu.et.*
```

Configure LDAP client defaults:

```bash
sudo sed -i "s|^TLS_CACERT.*|TLS_CACERT\t/etc/ldap/ldap.lab.ethernet.edu.et.crt|g" /etc/ldap/ldap.conf
```

## 6. Enable TLS in slapd

```bash
sudo mkdir -p /etc/ldap/scratch
sudo bash -c 'cat > /etc/ldap/scratch/olcTLS.ldif <<EOF
dn: cn=config
changetype: modify
replace: olcTLSCACertificateFile
olcTLSCACertificateFile: /etc/ldap/ldap.lab.ethernet.edu.et.crt
-
replace: olcTLSCertificateFile
olcTLSCertificateFile: /etc/ldap/ldap.lab.ethernet.edu.et.crt
-
replace: olcTLSCertificateKeyFile
olcTLSCertificateKeyFile: /etc/ldap/ldap.lab.ethernet.edu.et.key
EOF'
sudo ldapmodify -Y EXTERNAL -H ldapi:/// -f /etc/ldap/scratch/olcTLS.ldif
sudo systemctl restart slapd
```

## 7. Create base OUs

Create `add_ou.ldif` (replace DN):

```ldif
dn: ou=people,dc=ethernet,dc=edu,dc=et
objectClass: organizationalUnit
objectClass: top
ou: people

dn: ou=groups,dc=ethernet,dc=edu,dc=et
objectClass: organizationalUnit
objectClass: top
ou: groups

dn: ou=system,dc=ethernet,dc=edu,dc=et
objectClass: organizationalUnit
objectClass: top
ou: system
```

Load it:

```bash
sudo ldapadd -x -D 'cn=admin,dc=ethernet,dc=edu,dc=et' -W -H ldapi:/// -f /etc/ldap/scratch/add_ou.ldif
sudo ldapsearch -x -b 'dc=ethernet,dc=edu,dc=et' -H ldapi:/// | head
```

## 8. Create bind account for IdP/Radius

`idpuser` will be used by SimpleSAMLphp (and optionally by FreeRADIUS LDAP module) for bind/search.

```ldif
dn: cn=idpuser,ou=system,dc=ethernet,dc=edu,dc=et
objectClass: inetOrgPerson
cn: idpuser
sn: idpuser
givenName: idpuser
```

Load the account and set its password interactively, so the clear-text password is not stored in the LDIF:

```bash
sudo ldapadd -x -D 'cn=admin,dc=ethernet,dc=edu,dc=et' -W -H ldapi:/// -f /etc/ldap/scratch/add_idpuser.ldif
sudo ldappasswd -x -D 'cn=admin,dc=ethernet,dc=edu,dc=et' -W -S "cn=idpuser,ou=system,dc=ethernet,dc=edu,dc=et"
```

If you need to set the password in an LDIF, generate a salted hash interactively with `sudo slappasswd` and use its `{SSHA}...` output as `userPassword`; never put the plain-text password in the LDIF.

## 9. Add eduPerson schema (for federation attributes)

```bash
wget -O /tmp/eduperson.ldif https://raw.githubusercontent.com/REFEDS/eduperson/master/schema/openldap/eduperson.ldif
sudo ldapadd -Y EXTERNAL -H ldapi:/// -f /tmp/eduperson.ldif
```

(If the schema is already present, ldapadd will report it; continue.)

## 10. Create a test user

Create `testuser.ldif` (replace DN/domain):

```ldif
dn: uid=testuser,ou=people,dc=ethernet,dc=edu,dc=et
objectClass: inetOrgPerson
objectClass: eduPerson
uid: testuser
sn: User
givenName: Test
cn: Test User
displayName: Test User
mail: testuser@ethernet.edu.et
userPassword: <TESTUSER-PASSWORD>
eduPersonAffiliation: member
eduPersonScopedAffiliation: member@ethernet.edu.et
eduPersonPrincipalName: testuser@ethernet.edu.et
```

Load and set password (recommended via ldappasswd):

```bash
sudo ldapadd -x -D 'cn=admin,dc=ethernet,dc=edu,dc=et' -W -H ldapi:/// -f /etc/ldap/scratch/testuser.ldif
sudo ldappasswd -x -D 'cn=admin,dc=ethernet,dc=edu,dc=et' -W -S "uid=testuser,ou=people,dc=ethernet,dc=edu,dc=et"
```

## 11. Verify

```bash
ldapsearch -x -H ldapi:/// -b 'ou=people,dc=ethernet,dc=edu,dc=et' '(uid=testuser)' dn mail eduPersonPrincipalName
ldapwhoami -x -H ldapi:/// -D "uid=testuser,ou=people,dc=ethernet,dc=edu,dc=et" -W
ldapsearch -Y EXTERNAL -H ldapi:/// -b cn=config '(olcTLSCertificateFile=*)' olcTLSCertificateFile
```

## 12. Notes for the single-server lab

- FreeRADIUS and SimpleSAMLphp on the same machine can connect to LDAP via `127.0.0.1`/`ldapi:///`.
- Keep LDAP non-public unless required.
- For production, use proper CA-signed certs, password policies/overlays, and backups.
