FROM debian:bookworm-slim AS builder

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update -qq && \
    apt-get install -y gcc g++ make cmake \
    libfcgi-dev libxml2-dev libmemcached-dev libbrotli-dev \
    libboost-program-options-dev libcrypto++-dev libyajl-dev \
    libpqxx-dev zlib1g-dev libfmt-dev \
    postgresql-15 postgresql-server-dev-all dpkg-dev file ca-certificates git \
    --no-install-recommends && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /app

# EDATOS-5784: openstreetmap-cgimap source from OUR fork: the build context IS the local submodule clone
# (repos/openstreetmap-cgimap, see compose/override.local.yml), same approach as
# openstreetmap-website/osmcha-django/osmcha-frontend/osmx-adiff-builder. The submodule's own
# .dockerignore keeps out .git and local build/ artifacts. That clone needs core.autocrlf=false
# (no .gitattributes upstream to force LF on Windows checkouts). The 2 branding sed calls are kept.
COPY . /app
RUN sed -i 's#OpenStreetMap and contributors#osmseed is dedicated to the public domain except where otherwise noted.#g' include/cgimap/output_formatter.hpp \
&& sed -i 's#http://www.openstreetmap.org/copyright#https://github.com/osm-seed#g' include/cgimap/output_formatter.hpp
# Compile, install and remove source
RUN mkdir build && cd build && \
    CXXFLAGS="-fstack-protector-strong -Wformat -Werror=format-security -Wdate-time -D_FORTIFY_SOURCE=2" \
    cmake .. -DCMAKE_INSTALL_PREFIX=/usr -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=ON -DCMAKE_BUILD_TYPE=Release && \
    cmake --build . -j$(nproc) && \
    ctest --output-on-failure && \
    cmake --build . --target package

FROM debian:bookworm-slim

COPY --from=builder /app/build/*.deb /app_deb/

RUN apt-get update -qq && \
    apt install --no-install-recommends -y /app_deb/*.deb postgresql-client procps libfcgi-bin && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

RUN groupadd -g 61000 cgimap && \
    useradd -g 61000 -l -M -s /bin/false -u 61000 cgimap

EXPOSE 8000

# EDATOS-5784: osm-seed-local scripts (start.sh, liveness.sh), from the "osmseed" additional context.
COPY --from=osmseed ./*.sh .

# EDATOS-5941: common-metadata resolver run by the entrypoint wrapper (inert without the Swarm bootstrap
# file); libfcgi-bin above is for healthcheck.sh. See CLAUDE.md, "Deployment (Swarm)".
RUN apt-get update -qq && apt-get install -y --no-install-recommends python3 python3-venv     && python3 -m venv /opt/edatos-config/venv     && /opt/edatos-config/venv/bin/pip install --no-cache-dir psycopg2-binary==2.9.10 cryptography==46.0.3     && apt-get clean && rm -rf /var/lib/apt/lists/*
COPY --from=edatoscfg __init__.py deploy_env.py with-config.sh /opt/edatos-config/config/
COPY --from=edatoslib *.py /opt/edatos-config/edatos_config/
RUN sed -i 's/$//' /opt/edatos-config/config/with-config.sh /*.sh     && chmod 755 /opt/edatos-config/config/with-config.sh /*.sh
ENV EDATOS_CONFIG_TARGET=cgimap
ENTRYPOINT ["/opt/edatos-config/config/with-config.sh"]

CMD ["/start.sh"]
