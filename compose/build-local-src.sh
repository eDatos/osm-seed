#!/usr/bin/env bash
# Generates the app source tarballs from OUR local clones (no network, no GitHub),
# so that the web and cgimap builds are built with the code from our forks.
# git archive exports the COMMITTED content (LF, no .git). Run BEFORE:
#   docker compose -f compose/web.yml -f compose/override.local.yml build web cgimap
set -euo pipefail
cd "$(dirname "$0")/.."          # -> osm-seed/
git -C ../openstreetmap-website archive --format=tar HEAD > images/web/website-src.tar
git -C ../openstreetmap-cgimap  archive --format=tar \
  564e89349272097572063dcd6b8c32c049b823dc > images/cgimap/cgimap-src.tar
echo "Tars regenerated:"
echo "  images/web/website-src.tar   (openstreetmap-website 137ed39c)"
echo "  images/cgimap/cgimap-src.tar (openstreetmap-cgimap   564e8934)"
