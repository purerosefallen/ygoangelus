#!/bin/sh
set -eu
build() {
  docker buildx build --build-arg ARCH --build-arg NPM_TARBALL_CACHE --build-arg PREMAKE_REPO --build-arg PREMAKE_REF --build-arg SCRIPT_REPO --build-arg SCRIPT_REF --build-arg YGOPRO_REPO --build-arg YGOPRO_REF \
    --build-arg OCGCORE_REPO --build-arg OCGCORE_REF --build-arg GIT_IMAGE --build-arg BUILD_IMAGE --build-arg NODE_IMAGE "$@" .
}
image="$CI_REGISTRY_IMAGE:$CI_COMMIT_SHA-$ARCH"
results=$(mktemp -d)
trap 'rm -rf "$results"' EXIT
build --target ci-results --no-cache-filter ci-test,ci-smoke --output "type=local,dest=$results"
test -f "$results/tests-passed"
cat "$results/core-build.txt" "$results/script.sha" "$results/ygopro.sha"
build --target runtime --push -t "$image"
