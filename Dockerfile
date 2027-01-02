FROM rust:1.101.0-slim-trixie

RUN DEBIAN_FRONTEND=noninteractive apt-get update \
  && apt-get install -y --no-install-recommends \
    build-essential \
    ca-certificates \
    curl \
    git \
    libboost-dev \
    libboost-locale-dev \
    libgtest-dev \
    libleveldb-dev \
    libmarisa-dev \
    libopencc-data \
    libopencc-dev \
    libutfcpp-dev \
    libyaml-cpp-dev \
    pkg-config \
  && rm -rf /var/lib/apt/lists/*

# Use the same Xmake release as CI, built for the container architecture.
ARG BUILD_JOBS=4
RUN set -eux; \
  mkdir /tmp/xmake-src; \
  curl -fsSL -o /tmp/xmake.tar.gz https://github.com/xmake-io/xmake/releases/download/v3.1.3/xmake-v3.1.3.tar.gz; \
  echo 'b995cc16378bc826661537e1caed2d5b9c25d10581370e80086670b85d6b71ed  /tmp/xmake.tar.gz' | sha256sum -c -; \
  tar -xzf /tmp/xmake.tar.gz --strip-components=1 -C /tmp/xmake-src; \
  (cd /tmp/xmake-src && ./configure --prefix=/usr/local && make -j "$BUILD_JOBS" && make install); \
  rm -rf /tmp/xmake-src /tmp/xmake.tar.gz

WORKDIR /librime

ENV XMAKE_ROOT=y
ENV RIME_PLUGINS=charcode,lua,octagram,predict
# Cache pinned plugin sources independently of changes to librime's C++ files.
COPY xmake.lua VERSION ./
COPY xmake/ xmake/
RUN xmake rime_plugin_sources --plugins="$RIME_PLUGINS"
COPY . .

RUN set -eux; \
  utf8_header="$(dpkg-query -L libutfcpp-dev | grep '/utf8\.h$' | head -n 1)"; \
  test -f "$utf8_header"; \
  xmake f -m release --toolchain=gcc --deps=system -y \
    --includedirs="$(dirname "$utf8_header")" \
    --opencc_dict_dir=/usr/share/opencc \
    --merged_plugins=y --plugins="$RIME_PLUGINS"; \
  xmake build -j "$BUILD_JOBS"

RUN xmake test -v

# Consume the installed SDK without using the build tree or invoking CMake.
RUN set -eux; \
  xmake install -o dist -y; \
  sdk="$PWD/dist"; \
  export PKG_CONFIG_PATH="$sdk/lib/pkgconfig"; \
  unset LD_LIBRARY_PATH; \
  "$sdk/bin/rime_deployer"; \
  scratch="$(mktemp -d)"; \
  c++ -std=c++17 $(pkg-config --cflags rime) test/installed-sdk/smoke.cc \
    $(pkg-config --libs rime) "-Wl,-rpath,$sdk/lib" -o "$scratch/rime-sdk-smoke"; \
  (cd "$scratch" && for plugin in charcode lua octagram predict; do ./rime-sdk-smoke "$plugin"; done); \
  rm -rf "$scratch"
