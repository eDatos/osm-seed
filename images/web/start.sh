#!/usr/bin/env bash
workdir="/var/www"
export RAILS_ENV=production

setup_env_vars() {
  #### Setting up the production database
  cat <<EOF > "$workdir/config/database.yml"
production:
  adapter: postgresql
  host: ${POSTGRES_HOST}
  port: ${POSTGRES_PORT:-5432}
  database: ${POSTGRES_DB}
  username: ${POSTGRES_USER}
  password: ${POSTGRES_PASSWORD}
  encoding: utf8
EOF

  ##### Setting up S3 storage
  if [ "$RAILS_STORAGE_SERVICE" == "s3" ]; then
    [[ -z "$RAILS_STORAGE_REGION" || -z "$RAILS_STORAGE_BUCKET" ]] && {
      echo "Error: RAILS_STORAGE_REGION or RAILS_STORAGE_BUCKET not set."
      exit 1
    }

    cat <<EOF >> "$workdir/config/storage.yml"
s3:
  service: S3
  region: '$RAILS_STORAGE_REGION'
  bucket: '$RAILS_STORAGE_BUCKET'
EOF
    echo "S3 storage configuration set successfully."
  fi

  #### Fix translation files: replace {مجتمع} with {community} to prevent KeyError
  # This fixes the KeyError when template has Arabic placeholder but hash only has :community
  find "$workdir/node_modules/osm-community-index/i18n" -name "*.yaml" -type f -exec sed -i 's/{مجتمع}/{community}/g' {} \;


  #### Initializing an empty $workdir/config/settings.local.yml file, typically used for development settings
  echo "" > $workdir/config/settings.local.yml

  #### EDATOS-5806: render the CAS / OIDC connection settings into
  #### settings.local.yml from the CAS_* env vars. The OSM website registers the OpenID Connect
  #### provider only when cas_oidc_issuer is present, so leaving CAS_OIDC_ISSUER empty keeps the
  #### default (password) login. A nested YAML hash is far easier here than env -> config-gem.
  case "$CAS_OIDC_ISSUER" in http://*|https://*)
    CAS_SCOPE_YAML="[$(echo "${CAS_OIDC_SCOPE:-openid,profile,groups}" | sed 's/[[:space:]]//g; s/,/", "/g; s/^/"/; s/$/"/')]"
    cat <<EOF >> "$workdir/config/settings.local.yml"
cas_oidc_issuer: "${CAS_OIDC_ISSUER}"
cas_oidc_client_id: "${CAS_OIDC_CLIENT_ID}"
cas_oidc_client_secret: "${CAS_OIDC_CLIENT_SECRET}"
cas_oidc_redirect_uri: "${CAS_OIDC_REDIRECT_URI}"
cas_service_logout_url: "${CAS_SERVICE_LOGOUT_URL}"
cas_oidc_scope: ${CAS_SCOPE_YAML}
cas_app_code: "${CAS_APP_CODE:-CAPTURA_GEO}"
cas_acl_claim: "${CAS_ACL_CLAIM:-acl}"
cas_role_admin: "${CAS_ROLE_ADMIN:-ADMINISTRADOR}"
cas_role_osmcha: "${CAS_ROLE_OSMCHA:-TECNICO_DIFUSION}"
cas_role_mapper: "${CAS_ROLE_MAPPER:-TECNICO_PRODUCCION}"
EOF
    echo "[start.sh] CAS/OIDC provider configured (issuer: ${CAS_OIDC_ISSUER})."
    ;;
  esac

  #### EDATOS-5806: default map view for the region. Rendered into settings.local.yml from deploy.env
  #### (DEFAULT_MAP_*); consumed at request time by application_data -> OSM.defaultLocation (osm.js.erb
  #### fallback). If unset, OSM keeps the upstream default view (London).
  if [ -n "$DEFAULT_MAP_LAT" ] && [ -n "$DEFAULT_MAP_LON" ] && [ -n "$DEFAULT_MAP_ZOOM" ]; then
    cat <<EOF >> "$workdir/config/settings.local.yml"
default_map_lat: ${DEFAULT_MAP_LAT}
default_map_lon: ${DEFAULT_MAP_LON}
default_map_zoom: ${DEFAULT_MAP_ZOOM}
EOF
    echo "[start.sh] Default map view set (lat=${DEFAULT_MAP_LAT}, lon=${DEFAULT_MAP_LON}, zoom=${DEFAULT_MAP_ZOOM})."
  fi

  #### EDATOS-5829: external eDatos navbar (MetamacNavBar). Base URL rendered into settings.local.yml
  #### from deploy.env (EDATOS_NAVBAR_URL); read at request time by the layouts/_edatos_navbar partial
  #### (Settings.edatos_navbar_url) and by the CSP initializer. Empty keeps the navbar off.
  if [ -n "$EDATOS_NAVBAR_URL" ]; then
    cat <<EOF >> "$workdir/config/settings.local.yml"
edatos_navbar_url: "${EDATOS_NAVBAR_URL}"
EOF
    echo "[start.sh] eDatos navbar configured (url: ${EDATOS_NAVBAR_URL})."
  fi

  #### EDATOS-5831: eDatos design-system token sheet. URL rendered into settings.local.yml from
  #### deploy.env (EDATOS_THEME_CSS_URL); linked by layouts/_head.html.erb before alisios.scss and
  #### whitelisted by the CSP initializer. It publishes the --edatos-* custom properties (and the
  #### Open Sans / Blogger Sans @font-face rules) that the Alisios theme derives all its values from,
  #### so it is required whenever ALISIOS_THEME is on. Empty means the sheet is not linked.
  if [ -n "$EDATOS_THEME_CSS_URL" ]; then
    cat <<EOF >> "$workdir/config/settings.local.yml"
edatos_theme_css_url: "${EDATOS_THEME_CSS_URL}"
EOF
    echo "[start.sh] eDatos design tokens configured (url: ${EDATOS_THEME_CSS_URL})."
  fi

  #### EDATOS-5774: corporate "Alisios" theme toggle. Rendered into settings.local.yml from deploy.env
  #### (ALISIOS_THEME); read at request time by layouts/_head.html.erb (Settings.alisios_theme) to link
  #### the alisios stylesheet. The CSS itself is baked at image build; this only gates whether it loads.
  if [ "$ALISIOS_THEME" = "true" ] || [ "$ALISIOS_THEME" = "1" ]; then
    cat <<EOF >> "$workdir/config/settings.local.yml"
alisios_theme: true
EOF
    echo "[start.sh] Alisios corporate theme enabled."
  fi

  #### Setting up server_url and server_protocol
  SERVER_URL_CLEAN=$(echo "$SERVER_URL" | sed 's|/$||')
  sed -i -e 's/^server_protocol: ".*"/server_protocol: "'$SERVER_PROTOCOL'"/g' $workdir/config/settings.yml
  sed -i -e 's/^server_url: ".*"/server_url: "'$SERVER_URL_CLEAN'"/g' $workdir/config/settings.yml
  if [ "$SERVER_PROTOCOL" == "http" ]; then
    sed -i -e 's/config.force_ssl = true/config.force_ssl = false/' $workdir/config/environments/production.rb
    sed -i -e 's/config.assume_ssl = true/config.assume_ssl = false/' $workdir/config/environments/production.rb
  fi

  #### Extract domain from SERVER_URL and replace in production.conf
  SERVER_DOMAIN=$(echo "$SERVER_URL_CLEAN" | sed -e 's|^[^/]*//||' -e 's|^www\.||' -e 's|/.*$||')
  sed -i -e "s/SERVER_DOMAIN_PLACEHOLDER/$SERVER_DOMAIN/g" /etc/apache2/sites-available/production.conf

  ### Setting up website status
  sed -i -e 's/^status: ".*"/status: "'$WEBSITE_STATUS'"/g' $workdir/config/settings.yml

  #### Setting up mail sender
  sed -i -e 's/smtp_address: ".*"/smtp_address: "'$MAILER_ADDRESS'"/g' $workdir/config/settings.yml
  sed -i -e 's/smtp_port: .*/smtp_port: '$MAILER_PORT'/g' $workdir/config/settings.yml
  sed -i -e 's/smtp_domain: ".*"/smtp_domain: "'$MAILER_DOMAIN'"/g' $workdir/config/settings.yml

  if [ "$MAILER_AUTHENTICATION" == "" ]; then
    sed -i -e 's/smtp_authentication: .*/smtp_authentication: null/g' $workdir/config/settings.yml
    sed -i -e 's/smtp_user_name: .*/smtp_user_name: null/g' $workdir/config/settings.yml
    sed -i -e 's/smtp_password: .*/smtp_password: null/g' $workdir/config/settings.yml
  else
    sed -i -e 's/smtp_authentication: .*/smtp_authentication: "'$MAILER_AUTHENTICATION'"/g' $workdir/config/settings.yml
    sed -i -e 's/smtp_user_name: .*/smtp_user_name: "'$MAILER_USERNAME'"/g' $workdir/config/settings.yml
    sed -i -e 's/smtp_password: .*/smtp_password: "'$MAILER_PASSWORD'"/g' $workdir/config/settings.yml
  fi

  ### Setting up oauth id and key for iD editor
  sed -i -e 's/^oauth_application: ".*"/oauth_application: "'$OAUTH_CLIENT_ID'"/g' $workdir/config/settings.yml
  sed -i -e 's/^oauth_key: ".*"/oauth_key: "'$OAUTH_KEY'"/g' $workdir/config/settings.yml

  #### Setting up id key for the website
  sed -i -e 's/^id_application: ".*"/id_application: "'$OPENSTREETMAP_id_key'"/g' $workdir/config/settings.yml

  #### Setup env vars for memcached server
  sed -i -e 's/memcache_servers: \[\]/memcache_servers: "'$OPENSTREETMAP_memcache_servers'"/g' $workdir/config/settings.yml

  ## Setting up storage
  sed -i -e 's/avatar_storage: ".*"/avatar_storage: "'$OPENSTREETMAP_avatar_storage'"/g' $workdir/config/settings.yml
  sed -i -e 's/trace_file_storage: ".*"/trace_file_storage: "'$OPENSTREETMAP_trace_file_storage'"/g' $workdir/config/settings.yml
  sed -i -e 's/trace_image_storage: ".*"/trace_image_storage: "'$OPENSTREETMAP_trace_image_storage'"/g' $workdir/config/settings.yml
  sed -i -e 's/trace_icon_storage: ".*"/trace_icon_storage: "'$OPENSTREETMAP_trace_icon_storage'"/g' $workdir/config/settings.yml

  #### Setting up nominatim url
  sed -i -e 's/nominatim-api.openstreetmap.org/'$NOMINATIM_URL'/g' $workdir/config/settings.yml

  ## Setting up overpass url
  sed -i -e 's/overpass-api.openstreetmap.org/'$OVERPASS_URL'/g' $workdir/config/settings.yml
  sed -i -e 's/overpass-api.de/'$OVERPASS_URL'/g' $workdir/app/views/site/export.html.erb
  sed -i -e 's/overpass-api.de/'$OVERPASS_URL'/g' $workdir/app/assets/javascripts/index/export.js

  ## Setting up required credentials 
  if [ "$RAILS_MASTER_KEY" != "" ]; then
    echo $RAILS_CREDENTIALS_YML_ENC > config/credentials.yml.enc
    echo $RAILS_MASTER_KEY > config/master.key
  fi
  chmod 600 config/credentials.yml.enc config/master.key

  #### Adding doorkeeper_signing_key
  openssl genpkey -algorithm RSA -out private.pem
  chmod 400 /var/www/private.pem
  export DOORKEEPER_SIGNING_KEY=$(cat /var/www/private.pem | sed -e '1d;$d' | tr -d '\n')
  sed -i "s#PRIVATE_KEY#${DOORKEEPER_SIGNING_KEY}#" $workdir/config/settings.yml
}

setup_admin() {
  ### Create default admin and register default oauth apps
  if [ $ADMIN_MAIL != "" ] && [ ! -f $workdir/.admin_created ]; then
    echo "Creating user 'admin' ..."
    touch $workdir/.admin_created

    bundle exec rails runner "u = User.find_by(:display_name => 'admin'); \
        if (nil != u) then puts('User already exists'); exit(2) end;
        u = User.new(email:'$ADMIN_MAIL', display_name: 'admin'); \
        u.pass_crypt='$ADMIN_PASSWORD'; \
        u.pass_crypt_confirmation='$ADMIN_PASSWORD'; \
        u.save"'!'"; \
        u.activate"'!'"; \
        u.roles.create(:role => \"moderator\", :granter_id => u.id); \
        u.roles.create(:role => \"administrator\", :granter_id => u.id); \
        exit(0);"

    if [ $? -eq 0 ]; then # Success: 0
      echo "Creating user 'admin': Success!"
    else # Error: 1
      echo "Creating user 'admin': Failure!"
    fi

  fi
}

setup_oauth_apps() {
  # EDATOS-5926: seed the built-in OAuth2 apps (iD, web, OSMCha) with the FIXED uid/secret from the
  # common metadata; idempotent (find-or-create by uid). See lib/tasks/edatos_seed_oauth_apps.rake.
  if [ "$ADMIN_MAIL" != "" ]; then
    echo "Seeding OAuth2 applications (iD, web, OSMCha) ..."
    bundle exec rails oauth:edatos_seed_apps
  fi
}

restore_db() {
  export PGPASSWORD="$POSTGRES_PASSWORD"
  curl -s -o backup.sql "$BACKUP_FILE_URL" || {
    echo "Error: Failed to download backup file."
    exit 1
  }

  psql -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f backup.sql && \
    echo "Database restored successfully." || \
    { echo "Database restore failed."; exit 1; }
}

start_background_jobs() {
  while true; do
    pkill -f "rake jobs:work"
    bundle exec rake jobs:work --trace >> "$workdir/log/jobs_work.log" 2>&1 &
    echo "Restarted rake jobs at $(date)"
    sleep 1h
  done
}

log_and_tail() {
  local file=$1
  if [ -f "$file" ]; then
    echo "Logs from: $file"
    tail -F "$file" &
  else
    echo "⚠️ Log file not found: $file"
  fi
}

# EDATOS-5941: serve under OSM_BASE_PATH (empty = root), which must be the prefix the assets were
# compiled for. CGImap gets the path without it. See CLAUDE.md, "Deployment (Swarm)".
setup_base_path() {
  local conf=/etc/apache2/edatos-base-path.conf prefix="${OSM_BASE_PATH:-}" re
  rm -f "$conf"
  if [ "$prefix" != "${EDATOS_ASSETS_BASE_PATH:-}" ]; then
    echo "[start.sh] ERROR: OSM_BASE_PATH='$prefix' but the image's assets were compiled for '${EDATOS_ASSETS_BASE_PATH:-}' (build-arg RAILS_RELATIVE_URL_ROOT)." >&2
    exit 1
  fi
  [ -n "$prefix" ] || return 0

  export RAILS_RELATIVE_URL_ROOT="$prefix"
  re="$(printf '%s' "$prefix" | sed 's/[][\.*^$()+?{}|]/\\&/g')"
  cat > "$conf" <<EOF
Alias ${prefix} /var/www/public
<Location ${prefix}>
    PassengerBaseURI ${prefix}
    PassengerAppRoot /var/www
</Location>
ProxyFCGISetEnvIf "reqenv('REQUEST_URI') =~ m#^${re}(/.*)\$#" REQUEST_URI "\$1"
RewriteCond %{ENV:EXTERNAL_CGIMAP} =disabled
RewriteRule .? - [S=8]
RewriteRule ^${re}(/api/0\.6/map(\.json|\.xml)?)\$ fcgi://\${CGIMAP_URL}:\${CGIMAP_PORT}\$1 [P]
RewriteRule ^${re}(/api/0\.6/(node|way|relation|changeset)/[0-9]+(\.json|\.xml)?)\$ fcgi://\${CGIMAP_URL}:\${CGIMAP_PORT}\$1 [P]
RewriteRule ^${re}(/api/0\.6/(node|way|relation)/[0-9]+/history(\.json|\.xml)?)\$ fcgi://\${CGIMAP_URL}:\${CGIMAP_PORT}\$1 [P]
RewriteRule ^${re}(/api/0\.6/(node|way|relation)/[0-9]+/relations(\.json|\.xml)?)\$ fcgi://\${CGIMAP_URL}:\${CGIMAP_PORT}\$1 [P]
RewriteRule ^${re}(/api/0\.6/node/[0-9]+/ways(\.json|\.xml)?)\$ fcgi://\${CGIMAP_URL}:\${CGIMAP_PORT}\$1 [P]
RewriteRule ^${re}(/api/0\.6/(way|relation)/[0-9]+/full(\.json|\.xml)?)\$ fcgi://\${CGIMAP_URL}:\${CGIMAP_PORT}\$1 [P]
RewriteRule ^${re}(/api/0\.6/(nodes|ways|relations)(\.json|\.xml)?)\$ fcgi://\${CGIMAP_URL}:\${CGIMAP_PORT}\$1 [P]
RewriteRule ^${re}(/api/0\.6/changeset/[0-9]+/(upload|download)(\.json|\.xml)?)\$ fcgi://\${CGIMAP_URL}:\${CGIMAP_PORT}\$1 [P]
EOF
  echo "[start.sh] Serving under the path prefix ${prefix}."
}

# EDATOS-5941: an empty POSTGRES_HOST makes pg_isready probe the local socket forever, silently.
wait_for_postgres_host() {
  if [ -z "$POSTGRES_HOST" ]; then
    echo "[start.sh] ERROR: POSTGRES_HOST is empty (no .env.db locally, or unresolved configuration in Swarm)." >&2
    exit 1
  fi
}

setup_production() {
  setup_env_vars
  setup_base_path

  wait_for_postgres_host
  echo "Waiting for PostgreSQL to be ready..."
  until pg_isready -h "$POSTGRES_HOST" -p "${POSTGRES_PORT:-5432}"; do
    sleep 2
  done

  # Create the /passenger-instreg directory if it doesn’t exist. This is required in newer versions of Passenger.
  mkdir -p /var/run/passenger-instreg

  echo "Running database migrations..."
  time bundle exec rails db:migrate

  setup_admin
  setup_oauth_apps

  if [ "$EXTERNAL_CGIMAP" == "false" ]; then
    echo "Running cgimap..."
    ./cgimap.sh
  fi

  echo "Logging and tailing logs..."
  log_and_tail /var/www/log/production.log
  log_and_tail /var/www/log/jobs_work.log
  log_and_tail /var/log/apache2/error.log
  log_and_tail /var/log/apache2/access.log

  echo "Starting Apache server..."
  # EDATOS-5784: clean up stale PID files after a hot restart (e.g. suspending/resuming the machine)
  # the container restarts keeping its FS and apachectl aborts with "httpd already running",
  # leaving the container in a restart loop. Removing them before starting avoids this.
  rm -f /var/run/apache2/apache2.pid /var/run/apache2/*.pid
  start_background_jobs &
  # EDATOS-5941: the www. redirect of production.conf only applies on request (see that file).
  local www_redirect=""
  [ "$WWW_REDIRECT" = "true" ] && www_redirect="-DWWW_REDIRECT"
  apachectl -k start -DFOREGROUND $www_redirect
}

setup_development() {
  # EDATOS-5774: hot-reload development mode for the custom-osm stack (triggered by ENVIRONMENT=development,
  # set in compose/override.dev.yml via `up.sh --dev`). It reuses the SAME setup_env_vars() as production
  # (CAS/OIDC, server_url, iD OAuth, memcache, mailer, Nominatim/Overpass, credentials, doorkeeper key),
  # so the app behaves like production; only the serving process changes (rails server instead of
  # Apache/Passenger) and app/views + app/assets/stylesheets are bind-mounted from the host for live edits.
  export RAILS_ENV=development
  setup_env_vars

  # EDATOS-5774: setup_env_vars writes only the production: section in database.yml; add a development:
  # section pointing at the SAME apidb (same credentials) so `rails server -e development` connects.
  cat <<EOF >> "$workdir/config/database.yml"
development:
  adapter: postgresql
  host: ${POSTGRES_HOST}
  port: ${POSTGRES_PORT:-5432}
  database: ${POSTGRES_DB}
  username: ${POSTGRES_USER}
  password: ${POSTGRES_PASSWORD}
  encoding: utf8
EOF

  # EDATOS-5774: Rails 8 host authorization blocks non-local Host headers in development (e.g. OSMCha
  # reaching the OSM at host.docker.internal). Clear config.hosts so the dev server accepts them.
  # Written into the image's config/ (NOT the bind-mounted app/), regenerated on every start.
  cat <<'EOF' > "$workdir/config/initializers/zzz_edatos_dev_hosts.rb"
# EDATOS-5774: local development tweaks for custom-osm dev mode. Upstream-safe: this file only exists
# at runtime inside the container; it is not part of the openstreetmap-website tree.
if Rails.env.development?
  # Accept any Host header (Rails 8 host authorization) so OSMCha can reach the OSM at host.docker.internal.
  Rails.application.config.hosts.clear

  # Make sprockets-rails resolve asset URLs through the LIVE environment only, NOT the build's frozen
  # manifest. Its default resolve_assets_with is [:manifest, :environment], so the helper returns the
  # precompiled (digested, baked) path first and edits under app/assets never show up — even though the
  # live environment compiles the bind-mounted source correctly. Forcing [:environment] makes the helper
  # compute the digest from the current source and compile on demand. Set inside after_initialize + the
  # action_view load hook so it runs AFTER sprockets-rails has set its own value (else it's overwritten)
  # and on ActionView::Base, which actually carries the attribute.
  Rails.application.config.after_initialize do
    ActiveSupport.on_load(:action_view) do
      self.resolve_assets_with = [:environment] if respond_to?(:resolve_assets_with=)
    end
  end
end
EOF

  wait_for_postgres_host
  echo "Waiting for PostgreSQL to be ready..."
  until pg_isready -h "$POSTGRES_HOST" -p "${POSTGRES_PORT:-5432}"; do
    sleep 2
  done

  echo "Running database migrations (development)..."
  bundle exec rails db:migrate

  setup_admin
  setup_oauth_apps

  # EDATOS-5774: remove a stale rails server PID before starting (tmp -> /tmp symlink survives a
  # container restart), otherwise `rails server` finds it and exits with "A server is already running".
  rm -f "$workdir/tmp/pids/server.pid"

  # EDATOS-5774: background jobs (mail, etc.) as in production, then the dev server in foreground on :80
  # so the override.local.yml port mapping (WEB_PORT:80) keeps working unchanged. Logs go to stdout.
  start_background_jobs &
  echo "Starting Rails development server (hot-reload) on :80 ..."
  exec bundle exec rails server -e development -b 0.0.0.0 -p 80
}

####################### Setting up Development or Production mode #######################
if [ "$ENVIRONMENT" = "development" ]; then
  setup_development
else
  setup_production
fi
