ARG REPO_LOCATION

# retry wraps a command in a bounded retry loop so transient network failures
# (e.g. apk/apt CDN drops) during package installs don't flake CI builds.
# Defined once here and copied into each base stage that installs packages.
FROM scratch AS retry-tool
COPY --chmod=0755 <<'SH' /retry
#!/bin/sh
set -eu
# Capped linear backoff over ~5 minutes total. Reliability over speed: a
# sustained package-registry/CDN outage should not flake the build.
n=0
max=14
until "$@"; do
  n=$((n + 1))
  if [ "$n" -ge "$max" ]; then
    echo "retry: '$*' failed after ${n} attempts, giving up" >&2
    exit 1
  fi
  delay=$((n * 5))
  [ "$delay" -gt 30 ] && delay=30
  echo "retry: '$*' failed (attempt ${n}/${max}), retrying in ${delay}s" >&2
  sleep "$delay"
done
SH

################################
#   Dependency Installation    #
#            Stage             #
################################
FROM ubuntu:22.04 AS dep-setup-stage
SHELL ["/bin/bash", "-c"]

# Install deps
COPY --from=retry-tool /retry /usr/local/bin/retry
RUN retry apt-get update && retry apt-get install -y --no-install-recommends \
  build-essential \
  git \
  curl \
  ca-certificates \
  libssl-dev \
  clang \
  pkg-config

# Install rust
ENV RUST_VERSION=1.94
RUN curl https://sh.rustup.rs -sSf --retry 5 --retry-all-errors --retry-delay 2 | bash -s -- -y --default-toolchain ${RUST_VERSION} --profile minimal
ENV PATH="/root/.cargo/bin:${PATH}"

# Install cargo-binstall
RUN curl -L --proto '=https' --tlsv1.2 -sSf --retry 5 --retry-all-errors --retry-delay 2 https://raw.githubusercontent.com/cargo-bins/cargo-binstall/main/install-from-binstall-release.sh | bash

RUN cargo binstall cargo-chef cargo-auditable -y

################################
#    Local Repo Setup Stage    #
################################
FROM dep-setup-stage AS app-local-setup-stage

# Copy in the local workspace repository
COPY . /workspace

# Pull in the NUT bundle JSONs from an additional named build context. The
# kona-hardforks build.rs walks ancestors of CARGO_MANIFEST_DIR looking for an
# op-core/ sibling; placing the bundles at /workspace/op-core/nuts/bundles
# satisfies that walk without widening the primary rust/ context.
COPY --from=nuts-bundles / /workspace/op-core/nuts/bundles

################################
#   Remote Repo Setup Stage    #
################################
FROM dep-setup-stage AS app-remote-setup-stage
SHELL ["/bin/bash", "-c"]

ARG TAG
ARG REPOSITORY

# Clone kona at the specified tag. op-core is preserved alongside rust so the
# kona-hardforks build.rs ancestor walk finds the NUT bundles.
RUN git clone https://github.com/${REPOSITORY} repo && \
  cd repo && \
  git checkout "${TAG}" && \
  mv rust /workspace && \
  mv op-core /workspace/op-core

################################
#       App Build Stage        #
################################
FROM app-${REPO_LOCATION}-setup-stage AS app-setup

# We need a separate entrypoint to take advantage of docker's cache.
# If we didn't do this, the full build would be triggered every time the source code changes.
FROM dep-setup-stage AS build-entrypoint
ARG BIN_TARGET
ARG BUILD_PROFILE

WORKDIR /app

FROM build-entrypoint AS planner
# Triggers a cache invalidation if `app-setup` is modified.
COPY --from=app-setup /workspace .
RUN cargo chef prepare --recipe-path recipe.json

FROM build-entrypoint AS builder
# Since we only copy recipe.json, if the dependencies don't change, this step and the next one will be cached.
COPY --from=planner /app/recipe.json recipe.json

# Build dependencies - this is the caching Docker layer!
RUN RUSTFLAGS="-C target-cpu=generic" cargo chef cook --bin "${BIN_TARGET}" --locked --profile "${BUILD_PROFILE}" --recipe-path recipe.json

# Build application. This step will systematically trigger a cache invalidation if the source code changes.
COPY --from=app-setup /workspace .
# Build the application binary on the selected tag. Since we build the external dependencies in the previous step,
# this step will reuse the target directory from the previous step.
RUN RUSTFLAGS="-C target-cpu=generic" cargo auditable build --bin "${BIN_TARGET}" --locked --profile "${BUILD_PROFILE}"

# Export stage
FROM chainguard/wolfi-base:latest AS export-stage

ARG BIN_TARGET
ARG BUILD_PROFILE

# Fixed non-root user/group for runtime
ARG UID=10001
ARG GID=10001

# Install ca-certificates, openssl, libstdc++ for TLS + C++ runtime support.
COPY --from=retry-tool /retry /usr/local/bin/retry
RUN retry apk add --no-cache \
  ca-certificates \
  openssl \
  libstdc++ \
  bash \
  shadow

RUN update-ca-certificates

# Create non-root runtime user
RUN groupadd --gid ${GID} app \
 && useradd  --uid ${UID} --gid ${GID} \
            --home-dir /home/app --create-home \
            --shell /usr/sbin/nologin \
            app

# Copy in the binary from the build image.
COPY --from=builder "/app/target/${BUILD_PROFILE}/${BIN_TARGET}" "/usr/local/bin/${BIN_TARGET}"

# Copy in the entrypoint script.
COPY ./kona/docker/apps/entrypoint.sh /entrypoint.sh

# Ensure the entrypoint and binary are executable and readable by the non-root user
RUN chmod 0555 "/usr/local/bin/${BIN_TARGET}" \
 && chmod 0555 /entrypoint.sh

# Export the binary name to the environment.
ENV BIN_TARGET="${BIN_TARGET}"

# Drop privileges
USER ${UID}:${GID}

ENTRYPOINT [ "/entrypoint.sh" ]
