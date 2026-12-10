#!/bin/sh
# Regenerates ../Resources/lemma-mathjax.js from entry.js (needs node + npm, build time only).
set -e
cd "$(dirname "$0")"
npm install --no-audit --no-fund mathjax-full@3.2.2 esbuild >/dev/null
npx esbuild entry.js --bundle --format=iife --minify --platform=neutral \
  --main-fields=module,main --log-level=error --outfile=../Resources/lemma-mathjax.js
echo "Wrote Resources/lemma-mathjax.js"
