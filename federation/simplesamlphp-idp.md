# SimpleSAMLphp IdP (behind Traefik) - Ubuntu 24.04

Installs SimpleSAMLphp as a SAML Identity Provider on the backend server. Apache listens on the backend's private IP (example `10.0.0.20:8081`); Traefik runs on a separate server, terminates TLS, and routes `https://idp-xy.lab.ethernet.edu.et`. Replace `xy` with your university short domain code and the example private IPs with your own.

## 1. Prerequisites

- OpenLDAP running (see [../ldap/openldap.md](../ldap/openldap.md))
- DNS: `idp-xy.lab.ethernet.edu.et` -> Traefik server's public IP
- Private network connectivity from Traefik to the backend; allow backend TCP port 8081 only from the Traefik server's private IP.
- Replace placeholders: `idp-xy.lab.ethernet.edu.et`, `ethernet.edu.et`, `dc=ethernet,dc=edu,dc=et`

## 2. Install packages

```bash
sudo apt update
sudo apt install -y git zip unzip curl cron rsyslog logrotate \
  apache2 php php-mbstring php-date php-intl php-xml php-curl php-ldap \
  libpcre3 libpcre3-dev zlib1g-dev
```

Install Composer (if not already installed):

```bash
wget "https://getcomposer.org/installer" -O /tmp/composer-setup.php
sudo php /tmp/composer-setup.php --install-dir=/usr/local/bin --filename=composer
```

## 3. Install SimpleSAMLphp

```bash
sudo mkdir -p /var/simplesamlphp/{cert,config,metadata,data,log,cache,tmp}
cd /var/simplesamlphp
export COMPOSER_ALLOW_SUPERUSER=1
sudo -E composer config allow-plugins.simplesamlphp/composer-module-installer true
sudo -E composer config allow-plugins.simplesamlphp/composer-xmlprovider-installer true
sudo -E composer require simplesamlphp/simplesamlphp --update-no-dev
sudo -E composer require simplesamlphp/simplesamlphp-module-ldap --update-no-dev
ls vendor/simplesamlphp/simplesamlphp/modules/ldap
sudo cp vendor/simplesamlphp/simplesamlphp/config/config.php.dist config/config.php
sudo cp vendor/simplesamlphp/simplesamlphp/metadata/saml20-idp-hosted.php.dist metadata/saml20-idp-hosted.php
sudo chown -R www-data:www-data /var/simplesamlphp
```

The Composer plugin settings allow SimpleSAMLphp modules to be linked into the installation. Alternatively, run Composer as a non-root user.

## 4. Apache vhost (private network behind remote Traefik)

Replace `10.0.0.20` with the backend server's private IP. Bind Apache to that interface so the separate Traefik server can reach it:

```bash
sudo bash -c 'cat > /etc/apache2/ports.conf <<CONF
# Private backend interface; allow only the Traefik server through the firewall
Listen 10.0.0.20:8081
Listen 10.0.0.20:8082
CONF'
```

Create `/etc/apache2/sites-available/idp-xy.lab.ethernet.edu.et.conf`:

```apache
<VirtualHost 10.0.0.20:8081>
    ServerName idp-xy.lab.ethernet.edu.et
    DocumentRoot /var/www/html/idp-xy.lab.ethernet.edu.et

    Alias /simplesaml /var/simplesamlphp/vendor/simplesamlphp/simplesamlphp/public

    <Directory /var/simplesamlphp/vendor/simplesamlphp/simplesamlphp/public>
        Require all granted
        Options FollowSymLinks
        AllowOverride None
    </Directory>

    # Tell PHP/SSP the original scheme/host from Traefik
    SetEnvIf X-Forwarded-Proto "https" HTTPS=on
    RequestHeader set X-Forwarded-Proto "https" early
    SetEnv SIMPLESAMLPHP_CONFIG_DIR /var/simplesamlphp/config

    ErrorLog ${APACHE_LOG_DIR}/idp-error.log
    CustomLog ${APACHE_LOG_DIR}/idp-access.log combined
</VirtualHost>
```

Enable required modules/site:

If using UFW, allow the IdP port only from the Traefik server (example `10.0.0.10`). Ensure no broader firewall rule exposes port 8081:

```bash
sudo ufw allow from 10.0.0.10 to 10.0.0.20 port 8081 proto tcp
```

Then enable the Apache modules and site:

```bash
sudo mkdir -p /var/www/html/idp-xy.lab.ethernet.edu.et
echo '<h1>IdP host</h1>' | sudo tee /var/www/html/idp-xy.lab.ethernet.edu.et/index.html
sudo a2enmod alias headers rewrite
sudo a2dissite 000-default.conf || true
sudo a2ensite idp-xy.lab.ethernet.edu.et.conf
sudo apache2ctl configtest
sudo systemctl restart apache2
```

## 5. Configure SimpleSAMLphp (`config/config.php`)

Edit `/var/simplesamlphp/config/config.php` (key settings):

```php
'baseurlpath' => 'https://idp-xy.lab.ethernet.edu.et/simplesaml/',
'certdir' => '/var/simplesamlphp/cert/',
'metadatadir' => '/var/simplesamlphp/metadata',
'loggingdir' => '/var/simplesamlphp/log/',
'datadir' => '/var/simplesamlphp/data/',
'tempdir' => '/var/simplesamlphp/tmp/',
'cachedir' => '/var/simplesamlphp/cache/',
'technicalcontact_name' => 'FedOps Lab Admin',
'technicalcontact_email' => 'admin@ethernet.edu.et',
'timezone' => 'UTC',
'secretsalt' => '<RANDOM-HEX-SALT>',
'auth.adminpassword' => '<ADMIN-PASSWORD>',
'admin.checkforupdates' => false,
'showerrors' => false,
'errorreporting' => false,
'enable.saml20-idp' => true,
'module.enable' => [
    'core' => true,
    'admin' => true,
    'saml' => true,
    'ldap' => true,
],
'trusted.url.domains' => ['idp-xy.lab.ethernet.edu.et', 'sp-xy.lab.ethernet.edu.et'],
```

Create the writable cache directory and set ownership:

```bash
sudo mkdir -p /var/simplesamlphp/cache /var/simplesamlphp/tmp
sudo chown -R www-data:www-data /var/simplesamlphp
```

## 6. Configure LDAP authsource

Configure `/var/simplesamlphp/config/authsources.php`:

```php
<?php
$config = [
    'admin' => [ 'core:AdminPassword' ],

    'ldap-auth' => [
        'ldap:Ldap',
        'connection_string' => 'ldap://127.0.0.1',
        'encryption' => 'none',
        'version' => 3,
        'dnpattern' => 'uid=%username%,ou=people,dc=ethernet,dc=edu,dc=et',
        'search.enable' => true,
        'search.base' => ['ou=people,dc=ethernet,dc=edu,dc=et'],
        'search.scope' => 'sub',
        'search.attributes' => ['uid', 'mail'],
        'search.username' => 'cn=idpuser,ou=system,dc=ethernet,dc=edu,dc=et',
        'search.password' => '<IDPUSER-PASSWORD>',
        'attributes' => ['uid','cn','mail','givenName','sn','displayName','eduPersonPrincipalName','eduPersonScopedAffiliation','eduPersonAffiliation'],
    ],
];
```

## 7. Configure IdP metadata

Generate IdP signing cert:

```bash
cd /var/simplesamlphp/cert
sudo openssl req -newkey rsa:3072 -new -x509 -days 1095 -nodes \
  -out idp.crt -keyout idp.key -subj "/CN=idp-xy.lab.ethernet.edu.et"
sudo chown www-data:www-data idp.crt idp.key
sudo chmod 640 idp.key
```

Edit `/var/simplesamlphp/metadata/saml20-idp-hosted.php`:

```php
<?php
$metadata['https://idp-xy.lab.ethernet.edu.et/simplesaml/saml2/idp/metadata.php'] = [
    'host' => '__DEFAULT__',
    'privatekey' => 'idp.key',
    'certificate' => 'idp.crt',
    'auth' => 'ldap-auth',
    'scope' => ['ethernet.edu.et'],
    'attributes.NameFormat' => 'urn:oasis:names:tc:SAML:2.0:attrname-format:uri',
    'authproc' => [
        100 => ['class' => 'core:AttributeMap', 'name2oid'],
    ],
];
```

## 8. Verify

- Backend Apache: `curl -I http://10.0.0.20:8081/simplesaml/`
- From the Traefik server, verify the backend is reachable at `http://10.0.0.20:8081/simplesaml/`.
- Via Traefik: `https://idp-xy.lab.ethernet.edu.et/simplesaml/`
- Admin UI: `https://idp-xy.lab.ethernet.edu.et/simplesaml/admin` (use `auth.adminpassword`)
- Test LDAP authsource from the SSP admin "Test authentication sources" page.

## 9. Next

Register this IdP with your SP (or local test SP) by exchanging metadata:
- IdP metadata: `https://idp-xy.lab.ethernet.edu.et/simplesaml/saml2/idp/metadata.php`

Continue with [shibboleth-sp-eds.md](./shibboleth-sp-eds.md).
