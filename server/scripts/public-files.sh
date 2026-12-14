#!/bin/bash
# Copies the browser libraries the panel loads at runtime into public/.

root=$(cd "$(dirname "$0")/.." && pwd)

# source-map
target_sourcemap="${root}/public/source-map"
mkdir -p "$target_sourcemap"
cp "${root}/node_modules/source-map/dist/source-map.js" "${root}/public/source-map/source-map.min.js"
cp "${root}/node_modules/source-map/lib/mappings.wasm" "${root}/public/source-map/mappings.wasm"

# shiki
rm -rf "${root}/public/shiki"
cp -R "${root}/node_modules/shiki" "${root}/public/shiki"
