FROM debian:bookworm-20240812-slim
ENTRYPOINT ["/op-up"]
COPY op-up /op-up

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

# Install ca-certificates so that HTTPS requests work
RUN retry apt-get update && retry apt-get install -y ca-certificates

# Symlink onto the PATH
RUN ln -s /op-up /usr/local/bin/op-up
