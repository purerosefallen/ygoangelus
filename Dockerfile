ARG GIT_IMAGE=alpine/git:v2.52.0
ARG NODE_IMAGE=node:26-alpine
ARG BUILD_IMAGE=debian:trixie-slim
FROM ${GIT_IMAGE} AS resources
COPY ci/checkout.sh /usr/local/bin/checkout
ARG SCRIPT_REPO=https://code.moenext.com/nanahira/ygopro-scripts.git
ARG SCRIPT_REF=master
ARG YGOPRO_REPO=https://code.moenext.com/nanahira/ygopro.git
ARG YGOPRO_REF=server
RUN checkout "$SCRIPT_REPO" "$SCRIPT_REF" /resources/script && checkout "$YGOPRO_REPO" "$YGOPRO_REF" /tmp/ygopro /cards.cdb /lflist.conf && \
    git -C /resources/script rev-parse HEAD > /resources/script.sha && git -C /tmp/ygopro rev-parse HEAD > /resources/ygopro.sha && \
    cp /tmp/ygopro/cards.cdb /tmp/ygopro/lflist.conf /resources && rm -rf /resources/script/.git /tmp/ygopro

FROM ${BUILD_IMAGE} AS compiler
ARG DEBIAN_MIRROR=deb.debian.org
RUN if [ "$DEBIAN_MIRROR" != "deb.debian.org" ]; then \
      sed -i "s|http://deb.debian.org/|http://$DEBIAN_MIRROR/|g" /etc/apt/sources.list.d/debian.sources; \
    fi && apt-get update && apt-get install -y --no-install-recommends ca-certificates git curl \
    build-essential emscripten uuid-dev libssl-dev unzip && rm -rf /var/lib/apt/lists/*
COPY ci/checkout.sh /usr/local/bin/checkout
FROM compiler AS premake
ARG PREMAKE_REPO=https://github.com/premake/premake-core.git
ARG PREMAKE_REF=v5.0.0
RUN checkout "$PREMAKE_REPO" "$PREMAKE_REF" /premake && cd /premake && ./Bootstrap.sh && git rev-parse HEAD > /premake.sha
FROM compiler AS core
ARG OCGCORE_REPO=https://code.moenext.com/nanahira/ygopro-core.git
ARG OCGCORE_REF=master
ARG LUA_VERSION=5.4.9
ARG LUA_SHA256=2335b6c582a52654f94612bf10d2f4672805d05329aa6568b1d8cd9e5c6fb8e6
COPY --from=premake /premake/bin/release/premake5 /usr/local/bin/premake5
COPY --from=premake /premake.sha /usr/local/share/premake.sha
RUN checkout "$OCGCORE_REPO" "$OCGCORE_REF" /core && cd /core && \
    curl -fLSs --retry 3 "https://www.lua.org/ftp/lua-${LUA_VERSION}.tar.gz" -o /tmp/lua.tgz && \
    echo "$LUA_SHA256  /tmp/lua.tgz" | sha256sum -c - && tar xzf /tmp/lua.tgz && mv "lua-$LUA_VERSION" lua && \
    cp premake/lua.lua lua/premake5.lua && ln -sf premake/dll.lua dll.lua && \
    premake5 gmake --file=dll.lua --os=emscripten && make -C build config=release_wasm_esm -j4 && \
    mkdir -p /artifacts && cp build/bin/wasm_esm/Release/libocgcore.wasm /artifacts && \
    { git rev-parse HEAD; (cd /tmp && premake5 --version); cat /usr/local/share/premake.sha; emcc --version; echo "Lua $LUA_VERSION $LUA_SHA256"; cd /artifacts && sha256sum libocgcore.wasm; } > /artifacts/core-build.txt

FROM ${NODE_IMAGE} AS deps
WORKDIR /app
COPY package*.json ./
COPY ci/install-deps.mjs ./ci/install-deps.mjs
ARG NPM_TARBALL_CACHE=
RUN node ci/install-deps.mjs
FROM deps AS test-runtime
COPY . .
RUN npm run build
FROM test-runtime AS build
RUN npm prune --omit=dev
FROM ${NODE_IMAGE} AS runtime
WORKDIR /app
ENV NODE_ENV=production DEFAULT_OCGCORE_WASM_PATH=/app/engine/libocgcore.wasm
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY --from=build /app/package.json /app/LICENSE /app/config.example.yaml ./
COPY --from=core /artifacts ./engine
COPY --from=resources /resources ./ygopro
EXPOSE 3001
CMD ["node", "dist/main.js"]

FROM test-runtime AS ci-test
RUN npm run lint && npm test && npm run typecheck && touch /tests-passed

FROM runtime AS ci-smoke
COPY test ./test
ARG ARCH
RUN test "$(node -p 'process.arch === "x64" ? "amd64" : process.arch')" = "$ARCH" && node test/image-smoke.mjs

FROM scratch AS ci-results
COPY --from=ci-test /tests-passed /
COPY --from=ci-smoke /app/engine/core-build.txt /app/ygopro/script.sha /app/ygopro/ygopro.sha /

FROM runtime
