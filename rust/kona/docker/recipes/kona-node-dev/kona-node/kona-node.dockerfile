FROM ubuntu:latest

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

RUN retry apt-get update -y && retry apt-get upgrade -y && retry apt install -y ca-certificates

WORKDIR /

COPY kona-node/kona/target/release/kona-node /usr/local/bin

RUN mkdir -p /11155420

COPY kona-node/bootstores/sepolia.json /11155420/bootstore.json
COPY jwttoken/jwt.hex /

ENTRYPOINT [ "kona-node" ]
