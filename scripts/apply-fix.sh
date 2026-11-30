#!/usr/bin/env bash
# Applies the script from https://github.com/cloudflare/realtimekit-ui/pull/192
# to the INSTALLED package in node_modules (dist/es only). Nothing in this repo changes.
set -euo pipefail
SHA=7de7fa49ac7ce87fee8e6c3400d4a1c1880d50a6   # head of PR #192 when this repro was written
URL="https://raw.githubusercontent.com/harshbhx/realtimekit-ui/$SHA/scripts/fix-esm-imports.js"
# Downloaded outside the project: the script is CommonJS and this project is "type": "module".
TMP="$(mktemp -d)"
curl -fsSL "$URL" -o "$TMP/fix-esm-imports.js"
echo "fix script sha256: $(sha256sum "$TMP/fix-esm-imports.js" | cut -d' ' -f1)"
DIR="$(cd node_modules/@cloudflare/realtimekit-react-ui/dist/es && pwd -P)"
node "$TMP/fix-esm-imports.js" "$DIR"
echo "patched: $DIR"
