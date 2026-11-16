#!/usr/bin/env bash
# EDATOS-5941: Swarm healthcheck - a real FastCGI request, so a cgimap hung on a lost DB connection fails
# it (a process check does not). Any status below 500 is healthy: node 1 may well not exist.
out=$(REQUEST_METHOD=GET REQUEST_URI=/api/0.6/node/1 SCRIPT_NAME=/api/0.6/node/1 QUERY_STRING= \
  REMOTE_ADDR=127.0.0.1 SERVER_NAME=localhost SERVER_PORT=80 \
  timeout 20 cgi-fcgi -bind -connect 127.0.0.1:8000 2>/dev/null) || exit 1
status=$(printf '%s\n' "$out" | sed -n 's/^Status: *\([0-9][0-9]*\).*/\1/p' | head -n 1)
[ -n "$out" ] && [ "${status:-200}" -lt 500 ]
