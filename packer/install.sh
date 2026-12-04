#!/bin/bash
# Runs once, as root, on the temporary build instance. Whatever is installed
# here becomes part of the image.
set -euo pipefail

: "${WORDPRESS_VERSION:?}" "${WORDPRESS_SHA1:?}"

# Let first-boot setup finish, so it doesn't hold the package manager.
cloud-init status --wait >/dev/null || true

# --- Packages ----------------------------------------------------------------

dnf upgrade -y
dnf install -y \
  httpd \
  php8.3-fpm php8.3-cli php8.3-mysqlnd php8.3-gd php8.3-mbstring \
  php8.3-xml php8.3-intl php8.3-opcache php8.3-zip \
  amazon-efs-utils \
  mariadb105 \
  jq

# RDS certificate bundle, for the encrypted database connection.
mkdir -p /etc/pki/rds
curl -fsSL -o /etc/pki/rds/global-bundle.pem \
  https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem

# --- WordPress ---------------------------------------------------------------

curl -fsSL -o /tmp/wordpress.tar.gz "https://wordpress.org/wordpress-${WORDPRESS_VERSION}.tar.gz"
echo "${WORDPRESS_SHA1}  /tmp/wordpress.tar.gz" | sha1sum --check -
tar -xzf /tmp/wordpress.tar.gz -C /var/www/html --strip-components=1 --no-same-owner
rm /tmp/wordpress.tar.gz

# Permalink rules. WordPress can't write this file itself (see ownership below).
cat >/var/www/html/.htaccess <<'EOF'
# BEGIN WordPress
RewriteEngine On
RewriteRule .* - [E=HTTP_AUTHORIZATION:%{HTTP:Authorization}]
RewriteBase /
RewriteRule ^index\.php$ - [L]
RewriteCond %{REQUEST_FILENAME} !-f
RewriteCond %{REQUEST_FILENAME} !-d
RewriteRule . /index.php [L]
# END WordPress
EOF

# Health check for the load balancer. It doesn't depend on PHP or the database.
echo "ok" >/var/www/html/healthz.html

# Core files belong to root, so a compromised PHP process can't rewrite them.
# Only wp-content (uploads, plugins, themes) is writable by the web server.
# WordPress itself is updated by building a new image.
chown -R root:root /var/www/html
chown -R apache:apache /var/www/html/wp-content

# EFS will be mounted over wp-content and starts out empty; boot copies this in.
cp -a /var/www/html/wp-content /usr/share/wp-content-seed

# --- Apache and PHP ----------------------------------------------------------

cat >/etc/httpd/conf.d/wordpress.conf <<'EOF'
ServerTokens Prod
ServerSignature Off

# The load balancer terminates TLS and talks plain HTTP to the instance.
SetEnvIf X-Forwarded-Proto "https" HTTPS=on

<Directory "/var/www/html">
    AllowOverride All
    Options FollowSymLinks
    Require all granted
</Directory>

# wp-config.php is written at boot. Without this block, a visitor could run the
# web setup first and connect the site to their own database.
<Files "setup-config.php">
    Require all denied
</Files>
EOF

cat >/etc/php.d/99-wordpress.ini <<'EOF'
expose_php = Off
memory_limit = 256M
upload_max_filesize = 64M
post_max_size = 64M
EOF

# --- Check and clean up ------------------------------------------------------

# Fail the build now rather than finding out from the load balancer later.
httpd -t
systemctl enable --now php-fpm httpd
curl -fsS http://localhost/healthz.html

dnf clean all
