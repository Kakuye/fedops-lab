# Shibboleth SP v3 + Embedded Discovery Service (behind Traefik) - Ubuntu 24.04

Installs a Shibboleth Service Provider and the Embedded Discovery Service (EDS) on the backend server. Apache listens on the backend's private IP (example `10.0.0.20:8082`); Traefik runs on a separate server, terminates TLS, and routes `https://sp-xy.lab.ethernet.edu.et`. Replace `xy` with your university short domain code and the example private IPs with your own.

## 1. Prerequisites

- SimpleSAMLphp IdP running (see [./simplesamlphp-idp.md](./simplesamlphp-idp.md)) or another IdP
- DNS: `sp-xy.lab.ethernet.edu.et` -> Traefik server's public IP
- Private network connectivity from Traefik to the backend; allow backend TCP port 8082 only from the Traefik server's private IP.
- Replace placeholders: `sp-xy.lab.ethernet.edu.et`, `idp-xy.lab.ethernet.edu.et`, `ethernet.edu.et`

## 2. Install packages

```bash
sudo apt update
sudo apt install -y apache2 libapache2-mod-shib ntp openssl curl
```

## 3. Apache vhost (private network behind remote Traefik)

`/etc/apache2/ports.conf` should already include `Listen 10.0.0.20:8082` (from the IdP step). If not, replace `10.0.0.20` with the backend server's private IP:

```bash
echo "Listen 10.0.0.20:8082" | sudo tee -a /etc/apache2/ports.conf
```

Create `/etc/apache2/sites-available/sp-xy.lab.ethernet.edu.et.conf`:

```apache
<VirtualHost 10.0.0.20:8082>
    ServerName https://sp-xy.lab.ethernet.edu.et:443
    UseCanonicalName On
    ServerAdmin admin@ethernet.edu.et
    DocumentRoot /var/www/html/sp-xy.lab.ethernet.edu.et

    # Preserve original scheme from Traefik
    SetEnvIf X-Forwarded-Proto "https" HTTPS=on
    RequestHeader set X-Forwarded-Proto "https" early

    <Location /Shibboleth.sso>
        AuthType None
        Require all granted
        SetHandler shib
    </Location>

    <Location /secure>
        AuthType shibboleth
        ShibRequestSetting requireSession 1
        Require valid-user
    </Location>

    ErrorLog ${APACHE_LOG_DIR}/sp-error.log
    CustomLog ${APACHE_LOG_DIR}/sp-access.log combined
</VirtualHost>
```

Enable and restart:

If using UFW, allow the SP port only from the Traefik server (example `10.0.0.10`). Ensure no broader firewall rule exposes port 8082:

```bash
sudo ufw allow from 10.0.0.10 to 10.0.0.20 port 8082 proto tcp
```

Then create the content and enable the site:

```bash
sudo mkdir -p /var/www/html/sp-xy.lab.ethernet.edu.et/secure
cat <<'HTML' | sudo tee /var/www/html/sp-xy.lab.ethernet.edu.et/index.html
<h1>SP Host</h1>
<p><a href="/secure/">Protected resource</a></p>
HTML
cat <<'PHP' | sudo tee /var/www/html/sp-xy.lab.ethernet.edu.et/secure/index.php
<?php
echo "<h1>Protected resource</h1>";
echo "<p>Authenticated via Shibboleth.</p>";
echo "<pre>";
foreach ($_SERVER as $k => $v) {
  if (strpos($k, 'Shib') === 0 || strpos($k, 'eppn') !== false || strpos($k, 'mail') !== false) {
    echo htmlspecialchars($k) . " = " . htmlspecialchars($v) . "\n";
  }
}
echo "</pre>";
PHP
sudo a2enmod shib headers
sudo a2ensite sp-xy.lab.ethernet.edu.et.conf
sudo apache2ctl configtest
sudo systemctl restart apache2
```

## 4. Configure Shibboleth SP

Edit `/etc/shibboleth/shibboleth2.xml`.

### 4.1 Request mapper / entityID

Set the entityID to your SP URL (use HTTPS public URL, not localhost):

```xml
<ApplicationDefaults entityID="https://sp-xy.lab.ethernet.edu.et/shibboleth"
    REMOTE_USER="eppn subject-id pairwise-id persistent-id"
    cipherSuites="DEFAULT:!EXP:!LOW:!aNULL:!eNULL:!DES:!IDEA:!SEED:!RC4:!3DES:!kRSA:!SSLv2:!SSLv3:!TLSv1:!TLSv1.1">
```

### 4.2 Sessions (behind Traefik with TLS offload)

The browser-facing URLs and metadata remain HTTPS, but Traefik connects to Apache over plain HTTP. Set `handlerSSL="false"` for this HTTP backend hop:

```xml
<Sessions lifetime="28800" timeout="3600" relayState="ss:mem"
          checkAddress="false" handlerSSL="false" cookieProps="https"
          redirectLimit="exact">

    <SSO discoveryProtocol="SAMLDS"
         discoveryURL="https://sp-xy.lab.ethernet.edu.et/shibboleth-ds/index.html">
      SAML2
    </SSO>

    <Logout>SAML2 Local</Logout>
    <Handler type="MetadataGenerator" Location="/Metadata" signing="false"/>
    <Handler type="Status" Location="/Status" acl="127.0.0.1 ::1"/>
    <Handler type="Session" Location="/Session" showAttributeValues="true"/>
    <Handler type="DiscoveryFeed" Location="/DiscoFeed"/>
</Sessions>
```

`ServerName` and the metadata keep public URLs on HTTPS; `handlerSSL="false"` reflects that the Traefik-to-Apache connection is HTTP. Keep `cookieProps="https"` so browser cookies remain secure. The `shibd -t` warning that `handlerSSL` should be enabled is expected in this TLS-offloaded setup.

### 4.3 Load IdP metadata

For a local lab, point directly to the IdP metadata URL (simplest):

```xml
<MetadataProvider type="XML"
    url="https://idp-xy.lab.ethernet.edu.et/simplesaml/saml2/idp/metadata.php"
    backingFilePath="/var/cache/shibboleth/idp-metadata.xml"
    reloadInterval="7200">
</MetadataProvider>
```

For a federation, use the federation metadata provider instead (and validate signature).

If DNS or Traefik is not ready yet, fetch metadata from the local IdP vhost before starting `shibd`:

```bash
sudo curl -H 'Host: idp-xy.lab.ethernet.edu.et' \
  http://10.0.0.20:8081/simplesaml/saml2/idp/metadata.php \
  -o /var/cache/shibboleth/idp-metadata.xml
```

## 5. Attribute map

Ensure `/etc/shibboleth/attribute-map.xml` includes the attributes you release (ePPN, mail, displayName, eduPerson*). Ubuntu packages usually include sensible defaults.

## 6. Install Embedded Discovery Service (EDS)

```bash
cd /usr/local/src
sudo wget https://shibboleth.net/downloads/embedded-discovery-service/latest/shibboleth-embedded-ds-1.4.0.tar.gz -O shibboleth-eds.tar.gz
sudo tar xzf shibboleth-eds.tar.gz
cd shibboleth-embedded-ds-1.4.0
sudo apt install -y make
sudo make install
sudo cp /etc/shibboleth-ds/shibboleth-ds.conf /etc/apache2/conf-available/shibboleth-ds.conf
sudo a2enconf shibboleth-ds.conf
sudo systemctl reload apache2
```

Edit `/etc/shibboleth-ds/idpselect_config.js` to allow the SP's Shibboleth login handler:

```javascript
this.redirectAllow = [ "^https://sp-xy\\.lab\\.ethernet\\.edu\\.et/Shibboleth\\.sso/Login.*$" ];
```

## 7. SP metadata & IdP registration

Generate/view SP metadata:

```bash
curl -k https://sp-xy.lab.ethernet.edu.et/Shibboleth.sso/Metadata
```

Check the handlers directly from the backend using its private IP:

```bash
curl -H 'Host: sp-xy.lab.ethernet.edu.et' http://10.0.0.20:8082/Shibboleth.sso/Metadata
curl -H 'Host: sp-xy.lab.ethernet.edu.et' http://10.0.0.20:8082/Shibboleth.sso/DiscoFeed
```

Download/save it and register it in SimpleSAMLphp IdP (`metadata/saml20-sp-remote.php`), e.g.:

```php
<?php
$metadata['https://sp-xy.lab.ethernet.edu.et/shibboleth'] = [
  'AssertionConsumerService' => [[
    'index' => 1,
    'isDefault' => true,
    'Location' => 'https://sp-xy.lab.ethernet.edu.et/Shibboleth.sso/SAML2/POST',
    'Binding' => 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST',
  ]],
  'SingleLogoutService' => [[
    'Location' => 'https://sp-xy.lab.ethernet.edu.et/Shibboleth.sso/SLO/Redirect',
    'Binding' => 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect',
  ]],
  'NameIDFormat' => 'urn:oasis:names:tc:SAML:2.0:nameid-format:transient',
];
```

(Prefer importing the full SP metadata using SSP metadata converter/admin tools in real setups.)

## 8. Restart and test

```bash
sudo shibd -t
sudo systemctl restart shibd apache2
```

Test flow:

1. Open `https://sp-xy.lab.ethernet.edu.et/secure/`
2. You should be sent to EDS or directly to the IdP
3. Log in with `testuser@ethernet.edu.et` (LDAP user)
4. You should return to `/secure/` and see attributes

Useful checks:

```bash
sudo tail -f /var/log/shibboleth/shibd.log
sudo tail -f /var/log/apache2/sp-error.log
```

## 9. Remote Traefik notes

- Traefik runs on a separate server and owns public ports 80/443. Apache SP listens on the backend private IP at port 8082.
- Allow port 8082 through the backend firewall only from the Traefik server's private IP; do not expose it to the public Internet.
- With TLS offload, the public `ServerName` and metadata use HTTPS while the HTTP backend requires `handlerSSL="false"`.
- If you see redirect/cookie issues, verify `X-Forwarded-Proto` is passed and `cookieProps="https"`.
- For multi-SP deployments on the backend, use separate vhosts/ports and Traefik routers.
