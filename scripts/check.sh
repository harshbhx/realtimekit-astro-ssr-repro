#!/usr/bin/env bash
# Usage: scripts/check.sh expect-fail | expect-pass
# Builds the project, starts the production server, requests both pages and
# compares the result with what the mode expects.
#   /      uses client:load            (server-renders the React tree)
#   /only  uses client:only="react"    (never server-renders it)
set -uo pipefail
MODE="${1:?expect-fail or expect-pass}"

echo "== versions"
node -v
for p in astro @astrojs/react @astrojs/node @cloudflare/realtimekit-react-ui react react-dom; do
  echo "$p $(node -p "require('./node_modules/$p/package.json').version")"
done

echo "== plain Node import of the package"
if node --input-type=module -e "const m = await import('@cloudflare/realtimekit-react-ui'); console.log('import OK,', Object.keys(m).length, 'exports')" 2>import.err; then
  IMPORT=ok
else
  IMPORT=fail; grep -m1 -E "ERR_UNSUPPORTED_DIR_IMPORT" import.err | cut -c1-400
fi

echo "== astro build"
npm run build > build.log 2>&1; BUILD=$?
tail -3 build.log; echo "build exit code: $BUILD"

echo "== start server"
(node dist/server/entry.mjs > server.log 2>&1 &)
sleep 5
S_INDEX=$(curl -s -o index.html -w '%{http_code}' http://localhost:4321/)
S_ONLY=$(curl -s -o only.html -w '%{http_code}' http://localhost:4321/only)
pkill -f dist/server/entry.mjs || true
echo "GET /      (client:load)         -> HTTP $S_INDEX"
echo "GET /only  (client:only=\"react\") -> HTTP $S_ONLY"
grep -m1 -E "ERR_UNSUPPORTED_DIR_IMPORT" server.log | cut -c1-400

{
  echo "### $MODE"
  echo "| check | result |"; echo "|---|---|"
  echo "| plain Node import | $IMPORT |"
  echo "| astro build exit code | $BUILD |"
  echo "| GET / (client:load) | HTTP $S_INDEX |"
  echo "| GET /only (client:only) | HTTP $S_ONLY |"
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"

if [ "$MODE" = expect-fail ]; then
  if [ "$IMPORT" = fail ] && [ "$S_INDEX" = 500 ] && [ "$S_ONLY" = 200 ] && grep -q ERR_UNSUPPORTED_DIR_IMPORT server.log; then
    echo "RESULT: bug reproduced (client:load page returns 500 with ERR_UNSUPPORTED_DIR_IMPORT, client:only page works)"; exit 0
  fi
  echo "RESULT: the bug did NOT reproduce as described. Either it is fixed upstream or the setup drifted."; exit 1
else
  if [ "$IMPORT" = ok ] && [ "$BUILD" = 0 ] && [ "$S_INDEX" = 200 ] && [ "$S_ONLY" = 200 ] && grep -q "rtk-meeting" index.html; then
    echo "RESULT: works (client:load page returns 200 and the server-rendered HTML contains <rtk-meeting>)"; exit 0
  fi
  echo "RESULT: still failing"; exit 1
fi
