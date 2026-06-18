FROM debian:bookworm-20240812-slim
ENTRYPOINT ["/op-up"]
COPY op-up /op-up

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

# Install ca-certificates so that HTTPS requests work
RUN retry apt-get update && retry apt-get install -y ca-certificates

# Symlink onto the PATH
RUN ln -s /op-up /usr/local/bin/op-up
