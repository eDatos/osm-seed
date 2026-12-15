FROM ruby:3.3-slim AS builder

ENV DEBIAN_FRONTEND=noninteractive \
    workdir=/var/www \
    BUNDLE_PATH=/usr/local/bundle \
    GEM_HOME=/usr/local/bundle \
    GEM_PATH=/usr/local/bundle \
    PATH="/usr/local/bundle/bin:$PATH" \
    RAILS_ENV=production

WORKDIR $workdir

# Install base build dependencies
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    git curl gnupg build-essential \
    libarchive-dev zlib1g-dev libcurl4-openssl-dev \
    apache2 apache2-dev libapache2-mod-fcgid libapr1-dev libaprutil1-dev \
    postgresql-client libpq-dev libxml2-dev libyaml-dev \
    libgd-dev \
    libvips \
    pngcrush optipng advancecomp pngquant jhead jpegoptim gifsicle libjpeg-progs unzip\
    && curl -fsSL https://deb.nodesource.com/setup_24.x | bash - \
    && apt-get install -y nodejs \
    && npm install -g yarn svgo \
    && apt-get clean && rm -rf /var/lib/apt/lists/*


# EDATOS-5784: openstreetmap-website source from OUR fork: the build context IS the local submodule clone
# (repos/openstreetmap-website, see compose/web.yml), so this always builds whatever is currently
# checked out there -- same approach as osmcha-django/osmcha-frontend/osmx-adiff-builder. The
# submodule's own .dockerignore keeps out .git, node_modules, log/tmp.
COPY . $workdir

RUN gem install bundler && \
    bundle install && \
    yarn install && \
    bundle exec rake yarn:install

# EDATOS-5926: the iD served at /edit is the `iD` submodule's, not npm's: replace the dist/ yarn just
# installed, before assets:precompile. See CLAUDE.md, "Building images from the local clones".
RUN rm -rf $workdir/node_modules/@openstreetmap/id/dist
COPY --from=id . $workdir/node_modules/@openstreetmap/id/dist/

# Dummy config for precompile
RUN cp config/example.database.yml config/database.yml && \
    cp config/example.storage.yml config/storage.yml && \
    touch config/settings.local.yml && \
    chmod 600 config/database.yml

# Create dummy credentials
RUN rm -f config/credentials.yml.enc && \
    export RAILS_MASTER_KEY=$(openssl rand -hex 16) && \
    export SECRET_KEY_BASE=$(bundle exec rails secret) && \
    echo $RAILS_MASTER_KEY > config/master.key && \
    EDITOR="echo" RAILS_MASTER_KEY=$RAILS_MASTER_KEY bundle exec rails credentials:edit && \
    RAILS_MASTER_KEY=$RAILS_MASTER_KEY bundle exec rails runner "\
    require 'active_support/encrypted_configuration'; \
    require 'yaml'; \
    creds = ActiveSupport::EncryptedConfiguration.new(\
        config_path: 'config/credentials.yml.enc', \
        key_path: 'config/master.key', \
        env_key: 'RAILS_MASTER_KEY', \
        raise_if_missing_key: true \
    ); \
    credentials = { secret_key_base: '$SECRET_KEY_BASE' }; \
    creds.write(credentials.to_yaml); \
    puts 'Credentials configured correctly.'"

# EDATOS-5941: deployment path prefix baked into the compiled assets (image-url(), osm.js.erb). Empty =
# root; start.sh refuses to serve under any other prefix. See CLAUDE.md, "Deployment (Swarm)".
ARG RAILS_RELATIVE_URL_ROOT=""
# Precompiling assets for production without requiring secret RAILS_MASTER_KEY
RUN SECRET_KEY_BASE_DUMMY=1  \
    bundle exec i18n export && \
    bundle exec rails assets:precompile

# EDATOS-5784: apply patches for OSM (osm-seed-local, from the "osmseed" additional context)
COPY --from=osmseed patches/ /$workdir/
RUN patch /$workdir/config/initializers/doorkeeper.rb /$workdir/config/initializers/doorkeeper.rb.patch


FROM ruby:3.3-slim

ENV DEBIAN_FRONTEND=noninteractive \
    workdir=/var/www \
    BUNDLE_PATH=/usr/local/bundle \
    GEM_HOME=/usr/local/bundle \
    GEM_PATH=/usr/local/bundle \
    PATH="/usr/local/bundle/bin:$PATH" \
    RAILS_ENV=production \
    PATH="$PATH:$GEM_HOME/bin"

# Install base dependencies for Passenger gem compilation and runtime
# EDATOS-5774: git is also installed here — in RAILS_ENV=development (up.sh --dev) Rails loads the
# :development gem group, and overcommit/danger run `git` at load time; the builder stage had git but
# this runtime stage did not, which crashed `rails server` in the dev container (restart loop).
RUN BUILD_DEPS=" \
    build-essential \
    apache2-dev \
    libcurl4-openssl-dev \
    zlib1g-dev \
    libssl-dev \
    npm \
    " \
    && apt-get update && apt-get install -y --no-install-recommends \
    $BUILD_DEPS \
    libgd-dev \
    apache2 \
    libapache2-mod-fcgid \
    libpq5 \
    libxml2 \
    libyaml-0-2 \
    libarchive13 \
    file \
    pngcrush \
    optipng \
    advancecomp \
    pngquant \
    jhead \
    jpegoptim \
    gifsicle \
    postgresql-client \
    curl \
    libvips \
    nodejs \
    git \
    \
    && npm install -g svgo \
    \
    # Install Passenger as a gem and compile the Apache module
    \
    && gem install passenger --no-document \
    && yes | passenger-install-apache2-module --auto --languages ruby \
    && passenger-config validate-install --auto \
    \
    # Delete the build dependencies to reduce image size
    \
    && apt-get purge -y --auto-remove $BUILD_DEPS \
    \
    # libgd-dev is requiered by the app on run time to process gps files
    \
    && apt-get update && apt-get install -y --no-install-recommends libgd3 libgd-dev \
    \
    # Final cleanup
    \
    && apt-get clean && rm -rf /var/lib/apt/lists/*


# EDATOS-5784: Apache configuration (osm-seed-local, from the "osmseed" additional context)
COPY --from=osmseed config/production.conf /etc/apache2/sites-available/production.conf

RUN passenger-install-apache2-module --snippet > /etc/apache2/mods-available/passenger.load && \
    passenger-config build-native-support

RUN a2enmod headers setenvif proxy proxy_http proxy_fcgi fcgid rewrite lbmethod_byrequests passenger && \
    a2dissite 000-default && \
    a2ensite production && \
    echo "ServerName localhost" >> /etc/apache2/apache2.conf && \
    apache2ctl configtest

RUN echo '#!/bin/bash\nexec /usr/local/bin/ruby --yjit --yjit-exec-mem-size=64 "$@"' > /usr/local/bin/ruby_yjit && \
    chmod +x /usr/local/bin/ruby_yjit
    
WORKDIR $workdir

COPY --chown=www-data:www-data --from=builder /var/www /$workdir
COPY --from=builder /usr/local/bundle /usr/local/bundle

# EDATOS-5784: osm-seed-local files (customized settings.yml + entrypoint), from the "osmseed" context.
COPY --from=osmseed config/settings.yml $workdir/config/
COPY --from=osmseed start.sh liveness.sh $workdir/

RUN ln -s /tmp /var/www/tmp

RUN mkdir -p /var/www/log && \
    touch /var/www/log/production.log && \
    chown -R www-data:www-data /var/www/log /var/www/public && \
    chown -R www-data:www-data /var/www

# EDATOS-5941: common-metadata resolver run by the entrypoint wrapper (inert without the Swarm bootstrap
# file). Pins as in etc/edatos-config/Dockerfile; see CLAUDE.md, "Deployment (Swarm)".
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-venv \
    && python3 -m venv /opt/edatos-config/venv \
    && /opt/edatos-config/venv/bin/pip install --no-cache-dir psycopg2-binary==2.9.10 cryptography==46.0.3 \
    && apt-get clean && rm -rf /var/lib/apt/lists/*
COPY --from=edatoscfg __init__.py deploy_env.py with-config.sh /opt/edatos-config/config/
COPY --from=edatoslib *.py /opt/edatos-config/edatos_config/
RUN sed -i 's/\r$//' /opt/edatos-config/config/with-config.sh && chmod 755 /opt/edatos-config/config/with-config.sh
ENV EDATOS_CONFIG_TARGET=web
ARG RAILS_RELATIVE_URL_ROOT=""
ENV EDATOS_ASSETS_BASE_PATH=$RAILS_RELATIVE_URL_ROOT
ENTRYPOINT ["/opt/edatos-config/config/with-config.sh"]

CMD ["./start.sh"]
