#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
script="$repo_root/scripts/platform/reset-rootless-docker-service.sh"

echo "test: reset-rootless-docker-service uses explicit runtime env and process cleanup"

if [[ ! -f "$script" ]]; then
  echo "error: missing reset script at $script" >&2
  exit 1
fi

if ! grep -Fq 'pkill -u "$runtime_user" -x rootlesskit || true' "$script"; then
  echo "error: reset script does not clean up stale rootlesskit processes" >&2
  exit 1
fi

if ! grep -Fq 'pkill -u "$runtime_user" -x dockerd || true' "$script"; then
  echo "error: reset script does not clean up stale dockerd processes" >&2
  exit 1
fi

if ! grep -Fq 'pkill -u "$runtime_user" -x containerd || true' "$script"; then
  echo "error: reset script does not clean up stale containerd processes" >&2
  exit 1
fi

if ! grep -Fq 'sudo -u "$runtime_user" env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" systemctl --user restart docker' "$script"; then
  echo "error: reset script does not restart docker with explicit runtime env" >&2
  exit 1
fi

if ! grep -Fq 'sudo -u "$runtime_user" env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" journalctl --user -u docker.service -n 200 --no-pager' "$script"; then
  echo "error: reset script does not print docker journal on failure" >&2
  exit 1
fi

echo "ok: reset script smoke check passed"
