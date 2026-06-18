# retry wraps a command in a bounded retry loop so transient network failures
# (e.g. apt CDN drops) during package installs don't flake CI builds.
# Defined once here and copied into each base stage that installs packages.
FROM scratch AS retry-tool
COPY --chmod=0755 <<'SH' /retry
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

FROM golang:1.24.13-bookworm AS go-base

RUN go install github.com/tomwright/dasel/v2/cmd/dasel@master

FROM debian:12.7-slim AS base

SHELL ["/bin/bash", "-c"]

ENV PATH=/root/.cargo/bin:/root/.foundry/bin:$PATH
ENV DEBIAN_FRONTEND=noninteractive
ENV SHELL=/bin/bash

COPY --from=retry-tool /retry /usr/local/bin/retry
RUN retry apt-get update && retry apt-get install -y curl git jq build-essential

RUN curl --proto '=https' --tlsv1.2 -sSf --retry 5 --retry-all-errors --retry-delay 2 https://sh.rustup.rs > rustup.sh && \
  chmod +x ./rustup.sh && \
  sh rustup.sh -y

RUN source $HOME/.profile && rustup update nightly
RUN curl -L --retry 5 --retry-all-errors --retry-delay 2 https://foundry.paradigm.xyz | bash
RUN foundryup

FROM debian:12.7-slim

ENV PATH=/root/.cargo/bin:/root/.foundry/bin:$PATH
ENV DEBIAN_FRONTEND=noninteractive

COPY --from=retry-tool /retry /usr/local/bin/retry
RUN retry apt-get update && retry apt-get install -y bash curl jq

SHELL ["/bin/bash", "-c"]

COPY --from=base /root/.foundry/bin/forge /usr/local/bin/forge
COPY --from=base /root/.foundry/bin/cast /usr/local/bin/cast
COPY --from=base /root/.foundry/bin/anvil /usr/local/bin/anvil
COPY --from=go-base /go/bin/dasel /usr/local/bin/dasel
