#!/usr/bin/env bash
# Builds the web UI from the published Lumière commit named in web-commit, into nodejs-project/web.
set -euo pipefail
cd "$(dirname "$0")/.."
commit="$(cat web-commit)"
rm -rf .cache/web-src && mkdir -p .cache/web-src
git -C .cache/web-src init -q
git -C .cache/web-src fetch -q --depth 1 https://github.com/Adefender/Lumiere.git "$commit"
git -C .cache/web-src checkout -q FETCH_HEAD
rm -rf nodejs-project/web
(cd .cache/web-src && pnpm install --frozen-lockfile && node node_modules/webpack/bin/webpack.js --mode production --output-path "$PWD/../../nodejs-project/web")
find nodejs-project/web -name '*.map' -delete
test -f nodejs-project/web/index.html
