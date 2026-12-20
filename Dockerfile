FROM debian:13-slim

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

# Pin the four plugins from the previous Docker build. Keep dependency layers
# independent of edits to the librime sources.
COPY xmake/patches/charcode-cxx-export.patch /tmp/charcode-cxx-export.patch
RUN set -eux; \
  fetch_plugin() { \
    git init -q "$1"; \
    git -C "$1" remote add origin "https://github.com/$2.git"; \
    git -C "$1" fetch --depth 1 origin "$3"; \
    git -C "$1" checkout --detach FETCH_HEAD; \
  }; \
  fetch_plugin plugins/charcode rime/librime-charcode 55e7f563e999802d41a13ba02657c1be4b2011b4; \
  fetch_plugin plugins/lua hchunhui/librime-lua e4f42df4b6fe12c448926cf6d0a46fe594d92d9f; \
  fetch_plugin plugins/octagram lotem/librime-octagram 57d18b9f58e5284bd891d559f6bdd16cf60341e9; \
  fetch_plugin plugins/predict rime/librime-predict 920bd41ebf6f9bf6855d14fbe80212e54e749791; \
  git -C plugins/lua submodule update --init --depth 1 -- thirdparty; \
  git -C plugins/lua/thirdparty fetch --depth 1 origin 9e5bb71db1544913f8005dadc3df8439c00d08b7; \
  git -C plugins/lua/thirdparty checkout --detach FETCH_HEAD; \
  git -C plugins/charcode apply /tmp/charcode-cxx-export.patch; \
  rm /tmp/charcode-cxx-export.patch

COPY . .
ENV XMAKE_ROOT=y

RUN set -eux; \
  utf8_header="$(dpkg-query -L libutfcpp-dev | grep '/utf8\.h$' | head -n 1)"; \
  test -f "$utf8_header"; \
  xmake f -m release --toolchain=gcc --deps=system -y \
    --includedirs="$(dirname "$utf8_header")" \
    --opencc_dict_dir=/usr/share/opencc \
    --merged_plugins=y --plugins=charcode,lua,octagram,predict; \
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
