#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: install-restricted-docker-key.sh <workspace-user> <public-key-file>

Installs a forced-command SSH key for runtime account devd_<workspace-user>.
EOF
}

if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -ne 2 ]]; then
  usage >&2
  exit 1
fi

if [[ $EUID -ne 0 ]]; then
  echo "error: must run as root" >&2
  exit 1
fi

workspace_user="$1"
pubkey_file="$2"

if [[ ! "$workspace_user" =~ ^[a-z][a-z0-9_-]*$ ]]; then
  echo "error: workspace-user must match ^[a-z][a-z0-9_-]*$" >&2
  exit 1
fi

if [[ ! -f "$pubkey_file" ]]; then
  echo "error: public key file not found: $pubkey_file" >&2
  exit 1
fi

runtime_user="devd_${workspace_user}"
if ! id "$runtime_user" >/dev/null 2>&1; then
  echo "error: runtime user $runtime_user not found" >&2
  exit 1
fi

runtime_home="$(getent passwd "$runtime_user" | cut -d: -f6)"
auth_dir="$runtime_home/.ssh"
auth_file="$auth_dir/authorized_keys"

install -d -m 0700 -o "$runtime_user" -g "$runtime_user" "$auth_dir"
touch "$auth_file"
chown "$runtime_user:$runtime_user" "$auth_file"
chmod 0600 "$auth_file"

key_content="$(tr -d '\r\n' < "$pubkey_file")"
key_body="$(awk '{print $2}' "$pubkey_file")"
if [[ -z "$key_body" ]]; then
  echo "error: invalid public key format in $pubkey_file" >&2
  exit 1
fi

forced_opts='command="/usr/bin/docker system dial-stdio",no-agent-forwarding,no-port-forwarding,no-pty,no-user-rc,no-X11-forwarding'
line="$forced_opts $key_content"

if awk '{print $2}' "$auth_file" | grep -qx "$key_body"; then
  echo "info: key already installed for $runtime_user"
else
  printf '%s\n' "$line" >> "$auth_file"
  echo "info: installed restricted docker API key for $runtime_user"
fi
