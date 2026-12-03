#!/bin/sh
# Copies the server sources to a VPS. Usage: sh server/deploy/upload.sh root@IP
set -eu
[ $# -eq 1 ] || { echo "usage: $0 user@host" >&2; exit 1; }
cd "$(dirname "$0")/../.."
rsync -az --relative \
  --exclude .env --exclude .dart_tool --exclude build --exclude coverage \
  --exclude server/data \
  server packages/airpatch_protocol packages/airpatch_cli \
  "$1:/opt/airpatch/"
