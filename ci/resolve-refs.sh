#!/bin/sh
set -eu
resolve() {
  if echo "$2" | grep -Eq '^[0-9a-fA-F]{40}$'; then echo "$2"; return; fi
  refs=$(git ls-remote "$1" "refs/heads/$2" "refs/tags/$2" "refs/tags/$2^{}")
  resolved=$(echo "$refs" | awk '/\^\{\}$/ {print $1; exit}')
  if [ -z "$resolved" ]; then resolved=$(echo "$refs" | awk 'NF {print $1; exit}'); fi
  test -n "$resolved" || { echo "Unresolved ref $2 in $1" >&2; return 1; }
  echo "$resolved"
}
pin_image() {
  if command -v docker_ci_resolve_image >/dev/null 2>&1; then
    docker_ci_resolve_image "$1"
    return
  fi
  info=$(docker buildx imagetools inspect "$1")
  digest=$(printf '%s\n' "$info" | awk '$1 == "Digest:" { print $2; exit }')
  printf '%s\n' "$digest" | grep -Eq '^sha256:[0-9a-f]{64}$' || return 1
  printf '%s@%s\n' "${1%@*}" "$digest"
}
PREMAKE_REPO=${PREMAKE_REPO:-https://github.com/premake/premake-core.git}
PREMAKE_REF=${PREMAKE_REF:-v5.0.0}
SCRIPT_REPO=${SCRIPT_REPO:-https://code.moenext.com/nanahira/ygopro-scripts.git}
YGOPRO_REPO=${YGOPRO_REPO:-https://code.moenext.com/nanahira/ygopro.git}
OCGCORE_REPO=${OCGCORE_REPO:-https://code.moenext.com/nanahira/ygopro-core.git}
SCRIPT_REF=$(resolve "$SCRIPT_REPO" "${SCRIPT_REF:-master}")
YGOPRO_REF=$(resolve "$YGOPRO_REPO" "${YGOPRO_REF:-server}")
OCGCORE_REF=$(resolve "$OCGCORE_REPO" "${OCGCORE_REF:-master}")
GIT_IMAGE=$(pin_image "${GIT_IMAGE:-alpine/git:v2.52.0}")
NODE_IMAGE=$(pin_image "${NODE_IMAGE:-node:26-alpine}")
BUILD_IMAGE=$(pin_image "${BUILD_IMAGE:-debian:trixie-slim}")
export PREMAKE_REPO PREMAKE_REF SCRIPT_REPO YGOPRO_REPO OCGCORE_REPO SCRIPT_REF YGOPRO_REF OCGCORE_REF GIT_IMAGE NODE_IMAGE BUILD_IMAGE
for name in PREMAKE_REPO PREMAKE_REF SCRIPT_REPO YGOPRO_REPO OCGCORE_REPO SCRIPT_REF YGOPRO_REF OCGCORE_REF GIT_IMAGE NODE_IMAGE BUILD_IMAGE; do
  printf '%s=%s\n' "$name" "$(printenv "$name")"
done
