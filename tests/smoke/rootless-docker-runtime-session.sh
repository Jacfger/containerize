#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
script="$repo_root/scripts/platform/setup-rootless-docker.sh"

echo "test: setup-rootless-docker uses explicit runtime session env"

if grep -Fq 'sudo -iu "$runtime_user" bash -lc "$cmd"' "$script"; then
  echo "error: setup-rootless-docker.sh still uses sudo -iu for runtime commands" >&2
  exit 1
fi

if ! grep -Fq 'runtime_bus_address="unix:path=$runtime_dir/bus"' "$script"; then
  echo "error: setup-rootless-docker.sh does not define the runtime user DBus address" >&2
  exit 1
fi

if ! grep -Fq 'sudo -u "$runtime_user" env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" bash -lc "$cmd"' "$script"; then
  echo "error: setup-rootless-docker.sh does not pass explicit runtime env through sudo -u" >&2
  exit 1
fi

if ! grep -Fq 'runuser -u "$runtime_user" -- env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" bash -lc "$cmd"' "$script"; then
  echo "error: setup-rootless-docker.sh does not pass explicit runtime env through runuser" >&2
  exit 1
fi

echo "ok: runtime session env check passed"
