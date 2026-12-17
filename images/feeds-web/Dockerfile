# EDATOS-5926: single nginx for the three replication feeds (changeset :8082, adiff :8083, minute :8084).
# Replaces replication-web, minute-web and adiff-web. See CLAUDE.md, "The augmented-diff pipeline".
FROM nginx:alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
