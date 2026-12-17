#!/usr/bin/env bash
# EDATOS-5941: replication's half of the adiff seed (Swarm port of etc/scripts/bash/bootstrap-adiff.sh):
# initial state.txt + apidb dump to PBF, handed to adiff-builder through a sentinel. See CLAUDE.md.
set -euo pipefail

data_dir="${WORKING_DIRECTORY:-/mnt/data}"
osmx_dir="${OSMX_DIR:-/mnt/osmx}"
config="/osmdbt-config.yaml"
seed="$osmx_dir/seed.osm.pbf"
log() { echo "$(date +%F_%H:%M:%S): [seed] $*"; }

if [ -f "$osmx_dir/planet.osmx.done" ]; then
  [ -f "$data_dir/state.txt" ] || log "WARNING: planet.osmx is seeded but state.txt is missing; the feed restarts below the mirror and no adiff will be produced. Reseed (see CLAUDE.md, 'Reseeding')."
  exit 0
fi

if [ ! -f "$data_dir/state.txt" ]; then
  log "creating the initial state.txt (osmdbt-create-diff -s 1)"
  /osmdbt/build/src/osmdbt-create-diff -c "$config" -s 1
  if [ ! -f "$data_dir/state.txt" ]; then
    log "no pending changes (empty apidb): initial state.txt at sequence 1"
    printf 'sequenceNumber=1\ntimestamp=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$data_dir/state.txt"
  fi
fi
seq="$(sed -n 's/^sequenceNumber=//p' "$data_dir/state.txt" | tr -d '\r')"

if [ -f "$seed.done" ]; then
  log "dump already handed over ($seed.done); waiting for adiff-builder"
  exit 0
fi

log "dumping the apidb to $seed (osmosis), sequenceNumber=$seq"
rm -f "$seed" "$seed.tmp"
osmosis --read-apidb-current \
  "host=${POSTGRES_HOST}:${POSTGRES_PORT:-5432}" "database=${POSTGRES_DB}" \
  "user=${POSTGRES_USER}" "password=${POSTGRES_PASSWORD}" validateSchemaVersion=no \
  --write-pbf file="$seed.tmp"
mv "$seed.tmp" "$seed"
printf 'sequenceNumber=%s\n' "$seq" > "$seed.done.tmp"
mv "$seed.done.tmp" "$seed.done"
log "dump handed over to adiff-builder"
