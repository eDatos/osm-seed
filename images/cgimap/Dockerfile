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
    apt install --no-install-recommends -y /app_deb/*.deb postgresql-client procps && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

RUN groupadd -g 61000 cgimap && \
    useradd -g 61000 -l -M -s /bin/false -u 61000 cgimap

EXPOSE 8000

# EDATOS-5784: osm-seed-local scripts (start.sh, liveness.sh), from the "osmseed" additional context.
COPY --from=osmseed ./*.sh .

CMD ["/start.sh"]
