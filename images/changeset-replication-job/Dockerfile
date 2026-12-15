# EDATOS-5941: modern Ruby base (ruby:2.4 is EOL on archived apt repos), pinned upstream commit and no
# awscli (CLOUDPROVIDER=none here). See CLAUDE.md, "Deployment (Swarm)".
FROM ruby:3.3-slim-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends \
      git ca-certificates build-essential libpq-dev libxml2-dev procps python3 python3-venv \
    && apt-get clean && rm -rf /var/lib/apt/lists/*
ARG CHANGESET_REPLICATION_COMMIT=631529b6c8467852feb15d8246f40288515381ec
RUN git clone https://github.com/zerebubuth/openstreetmap-changeset-replication.git /app \
    && git -C /app checkout "$CHANGESET_REPLICATION_COMMIT"
WORKDIR /app
# EDATOS-5941: Ruby >= 3.1 (Psych 4) refuses the Time the script stores in state.yaml; PGconn and
# xml/libxml are legacy aliases of pg/libxml-ruby. Patched in the clone, not upstream.
RUN sed -i -e 's/YAML\.load(/YAML.unsafe_load(/g' -e 's/PGconn\.connect/PG::Connection.new/g' \
      -e "s#require ['\"]xml/libxml['\"]#require 'libxml'; include LibXML#" replicate_changesets.rb \
    && grep -q 'YAML.unsafe_load' replicate_changesets.rb
RUN gem install pg -v 1.5.9 && gem install libxml-ruby -v '~> 5.0'
COPY start.sh .
RUN sed -i 's/\r$//' start.sh && chmod +x replicate_changesets.rb start.sh

# EDATOS-5941: common-metadata resolver run by the entrypoint wrapper (inert without the bootstrap file).
RUN python3 -m venv /opt/edatos-config/venv \
    && /opt/edatos-config/venv/bin/pip install --no-cache-dir psycopg2-binary==2.9.10 cryptography==46.0.3
COPY --from=edatoscfg __init__.py deploy_env.py with-config.sh /opt/edatos-config/config/
COPY --from=edatoslib *.py /opt/edatos-config/edatos_config/
RUN sed -i 's/\r$//' /opt/edatos-config/config/with-config.sh && chmod 755 /opt/edatos-config/config/with-config.sh
ENV EDATOS_CONFIG_TARGET=changeset-replication
ENTRYPOINT ["/opt/edatos-config/config/with-config.sh"]
CMD ["/app/start.sh"]
