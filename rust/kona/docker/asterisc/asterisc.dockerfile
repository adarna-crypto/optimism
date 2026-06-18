FROM ubuntu:22.04

ENV SHELL=/bin/bash
ENV DEBIAN_FRONTEND noninteractive

# todo: pin `nightly` version
ENV RUST_VERSION nightly

# retry wraps a command in a bounded retry loop so transient network failures
# (e.g. apt CDN drops) during package installs don't flake CI builds.
COPY --chmod=0755 <<'SH' /usr/local/bin/retry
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

RUN retry apt-get update && retry apt-get install --assume-yes --no-install-recommends \
  ca-certificates \
  build-essential \
  curl \
  g++-riscv64-linux-gnu \
  libc6-dev-riscv64-cross \
  binutils-riscv64-linux-gnu \
  llvm \
  clang \
  make \
  cmake \
  git

# Install Rustup and Rust
RUN curl https://sh.rustup.rs -sSf --retry 5 --retry-all-errors --retry-delay 2 | bash -s -- -y --default-toolchain ${RUST_VERSION} --component rust-src
ENV PATH="/root/.cargo/bin:${PATH}"

# Set up the env vars to instruct rustc to use the correct compiler and linker
# and to build correctly to support the Cannon processor
ENV CC_riscv64_unknown_none_elf=riscv64-linux-gnu-gcc \
  CXX_riscv64_unknown_none_elf=riscv64-linux-gnu-g++ \
  CARGO_TARGET_RISCV64_UNKNOWN_NONE_ELF_LINKER=riscv64-linux-gnu-gcc \
  RUSTFLAGS="-Clink-arg=-e_start -Ctarget-feature=-c,-zicsr,-zifencei,-zicntr,zihpm" \
  CARGO_BUILD_TARGET="riscv64imac-unknown-none-elf" \
  RUSTUP_TOOLCHAIN=${RUST_VERSION}
