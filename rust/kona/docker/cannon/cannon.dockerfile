FROM ubuntu:22.04

ENV SHELL=/bin/bash
ENV DEBIAN_FRONTEND=noninteractive

# retry wraps a command in a bounded retry loop so transient network failures
# (e.g. apt CDN drops) during package installs don't flake CI builds.
COPY --chmod=0755 <<'SH' /usr/local/bin/retry
#!/bin/sh
set -eu
n=0
until "$@"; do
  n=$((n + 1))
  if [ "$n" -ge 5 ]; then
    echo "retry: '$*' failed after ${n} attempts, giving up" >&2
    exit 1
  fi
  echo "retry: '$*' failed (attempt ${n}/5), retrying in $((n * 3))s" >&2
  sleep $((n * 3))
done
SH

# MIPS64 cross-compilation toolchain — the only thing that must be frozen
# in a Docker image because apt package versions are not deterministically pinnable.
# Everything else (Rust, Go, mise, just) is installed on top from pinned version sources.
RUN retry apt-get update && retry apt-get install --assume-yes --no-install-recommends \
  ca-certificates \
  build-essential \
  curl \
  g++-mips64-linux-gnuabi64 \
  libc6-dev-mips64-cross \
  binutils-mips64-linux-gnuabi64 \
  llvm \
  clang \
  make \
  cmake \
  git
