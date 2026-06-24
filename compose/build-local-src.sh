#!/usr/bin/env bash
# Genera los tarballs de código de la app desde NUESTROS clones locales (sin red ni GitHub),
# para que los builds de web y cgimap se construyan con el código de nuestros forks.
# git archive exporta el contenido COMMITEADO (LF, sin .git). Ejecutar ANTES de
#   docker compose -f compose/web.yml -f compose/override.local.yml build web cgimap
set -euo pipefail
cd "$(dirname "$0")/.."          # -> osm-seed/
git -C ../openstreetmap-website archive --format=tar HEAD > images/web/website-src.tar
git -C ../openstreetmap-cgimap  archive --format=tar \
  564e89349272097572063dcd6b8c32c049b823dc > images/cgimap/cgimap-src.tar
echo "Tars regenerados:"
echo "  images/web/website-src.tar   (openstreetmap-website 137ed39c)"
echo "  images/cgimap/cgimap-src.tar (openstreetmap-cgimap   564e8934)"
