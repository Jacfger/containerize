#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: create-runtime-user.sh <workspace-user>

Creates or reconciles runtime account: devd_<workspace-user>

Environment overrides:
  RUNTIME_HOME_ROOT   Base directory for runtime homes (default: /srv/dev-runtime)
  RUNTIME_SHELL       Login shell for runtime account (default: /bin/bash)
EOF
}

if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -ne 1 ]]; then
  usage >&2
  exit 1
fi

if [[ $EUID -ne 0 ]]; then
  echo "error: must run as root" >&2
  exit 1
fi

workspace_user="$1"
if [[ ! "$workspace_user" =~ ^[a-z][a-z0-9_-]*$ ]]; then
  echo "error: workspace-user must match ^[a-z][a-z0-9_-]*$" >&2
  exit 1
fi

runtime_user="devd_${workspace_user}"
if (( ${#runtime_user} > 31 )); then
  echo "error: runtime account '$runtime_user' exceeds 31 chars" >&2
  exit 1
fi

home_root="${RUNTIME_HOME_ROOT:-/srv/dev-runtime}"
runtime_home="${home_root}/${runtime_user}"
runtime_shell="${RUNTIME_SHELL:-/bin/bash}"

# Runtime users must be able to traverse the shared parent to reach their own homes.
install -d -m 0711 "$home_root"

if id "$runtime_user" >/dev/null 2>&1; then
  existing_home="$(getent passwd "$runtime_user" | cut -d: -f6)"
  if [[ "$existing_home" != "$runtime_home" ]]; then
    echo "error: $runtime_user exists with home '$existing_home' (expected '$runtime_home')" >&2
    exit 1
  fi
  echo "info: runtime account $runtime_user already exists"
else
  useradd --create-home --home-dir "$runtime_home" --shell "$runtime_shell" "$runtime_user"
  echo "info: created runtime account $runtime_user"
fi

passwd -l "$runtime_user" >/dev/null 2>&1 || true
gpasswd -d "$runtime_user" sudo >/dev/null 2>&1 || true

install -d -m 0700 -o "$runtime_user" -g "$runtime_user" "$runtime_home/.ssh"
touch "$runtime_home/.ssh/authorized_keys"
chown "$runtime_user:$runtime_user" "$runtime_home/.ssh/authorized_keys"
chmod 0600 "$runtime_home/.ssh/authorized_keys"

echo "info: $runtime_user ready"
echo "info: home=$runtime_home"
echo "info: sudo-group-membership=$(id -nG "$runtime_user" | tr ' ' ',')"
