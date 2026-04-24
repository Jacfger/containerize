#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
script="$repo_root/scripts/platform/setup-rootless-docker.sh"

echo "test: setup-rootless-docker handles manual rootless mode"

if ! grep -Fq 'systemd_available="false"' "$script"; then
  echo "error: setup-rootless-docker.sh does not track whether user systemd is available" >&2
  exit 1
fi

if ! grep -Fq 'runtime_home="$(getent passwd "$runtime_user" | cut -d: -f6)"' "$script"; then
  echo "error: setup-rootless-docker.sh does not resolve the runtime user home explicitly" >&2
  exit 1
fi

if ! grep -Fq 'set -euo pipefail; export HOME=' "$script"; then
  echo "error: setup-rootless-docker.sh manual mode does not fail on intermediate command errors" >&2
  exit 1
fi

if ! grep -Fq 'mkdir -p -- "$XDG_RUNTIME_DIR"' "$script"; then
  echo "error: setup-rootless-docker.sh manual mode does not create the runtime dir safely" >&2
  exit 1
fi

echo "ok: rootless manual mode check passed"
