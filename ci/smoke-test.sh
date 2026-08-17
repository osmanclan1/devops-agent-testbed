#!/usr/bin/env bash
# Smoke-test a built image before it is trusted anywhere: run it, wait until it
# is actually reachable, then assert on real HTTP responses.
#
# Usage: bash ci/smoke-test.sh <image-ref>
set -euo pipefail

IMAGE="${1:?usage: bash ci/smoke-test.sh <image-ref>}"
PORT="${PORT:-8081}"
CONTAINER="smoke-$$"
BASE="http://127.0.0.1:${PORT}"

cleanup() {
    echo "--- container logs (tail) ---"
    docker logs "$CONTAINER" 2>&1 | tail -n 20 || true
    docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker run -d --name "$CONTAINER" -p "127.0.0.1:${PORT}:80" "$IMAGE" >/dev/null

# Poll for readiness instead of sleeping a fixed interval and hoping.
ready=0
for _ in $(seq 1 30); do
    if curl -fsS -o /dev/null "${BASE}/healthz"; then
        ready=1
        break
    fi
    sleep 1
done
if [ "$ready" -ne 1 ]; then
    echo "FAIL: container never became reachable on ${BASE}/healthz"
    exit 1
fi
echo "OK   /healthz -> reachable"

# Assert a path returns 200 *and* the actual SPA document, not just any 200.
assert_spa_document() {
    local path="$1" response status body
    response="$(curl -sS -w $'\n%{http_code}' "${BASE}${path}")"
    status="$(printf '%s' "$response" | tail -n 1)"
    body="$(printf '%s' "$response" | sed '$d')"

    if [ "$status" != "200" ]; then
        echo "FAIL: ${path} -> HTTP ${status} (expected 200)"
        exit 1
    fi
    if ! printf '%s' "$body" | grep -q '<div id="root">'; then
        echo "FAIL: ${path} -> HTTP 200 but body is not the SPA document"
        exit 1
    fi
    if ! printf '%s' "$body" | grep -q 'src="/assets/'; then
        echo "FAIL: ${path} -> SPA document does not reference a built /assets bundle"
        exit 1
    fi
    echo "OK   ${path} -> 200 + SPA document referencing /assets"
}

# Root route.
assert_spa_document "/"

# Deep link: this is the check that proves SPA-fallback routing works. Root
# alone passes even when every deep link 404s, so root-only is not a real test.
assert_spa_document "/unit/1/lesson/1a"

# The hashed bundle referenced by index.html must really be in the image, and a
# missing asset must 404 rather than being swallowed by the SPA fallback (which
# would hand clients an HTML page under a .js URL).
bundle="$(curl -fsS "${BASE}/" | grep -o '/assets/[A-Za-z0-9._-]*\.js' | head -n 1)"
if [ -z "$bundle" ]; then
    echo "FAIL: could not find a JS bundle reference in index.html"
    exit 1
fi
bundle_bytes="$(curl -fsS "${BASE}${bundle}" | wc -c)"
if [ "$bundle_bytes" -lt 1000 ]; then
    echo "FAIL: ${bundle} served only ${bundle_bytes} bytes"
    exit 1
fi
echo "OK   ${bundle} -> 200 (${bundle_bytes} bytes)"

missing_status="$(curl -sS -o /dev/null -w '%{http_code}' "${BASE}/assets/definitely-missing.js")"
if [ "$missing_status" != "404" ]; then
    echo "FAIL: /assets/definitely-missing.js -> HTTP ${missing_status} (expected 404)"
    exit 1
fi
echo "OK   missing asset -> 404 (SPA fallback is not swallowing asset misses)"

echo "smoke test passed for ${IMAGE}"
