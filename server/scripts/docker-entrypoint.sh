#!/bin/sh
# Images before the logspy user wrote /app/data and /app/log as root. Hand them
# over once, then run the server without root.
set -e

if [ "$(id -u)" = 0 ]; then
  find /app/data /app/log ! -user logspy -exec chown logspy:logspy {} + ||
    echo "logspy: could not change the owner of /app/data or /app/log; user 10001 needs to write there" >&2
  exec su-exec logspy "$@"
fi
exec "$@"
