#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ensure-runtime-docker-key.sh <workspace-user> [--container-name <name>] [--key-path <path>] [--preflight]

Ensures the workspace has a persistent runtime Docker SSH keypair and installs the
derived public key for runtime account devd_<workspace-user>.
EOF
}

if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -lt 1 ]]; then
  usage >&2
  exit 1
fi

workspace_user="$1"
shift

if [[ ! "$workspace_user" =~ ^[a-z][a-z0-9_-]*$ ]]; then
  echo "error: workspace-user must match ^[a-z][a-z0-9_-]*$" >&2
  exit 1
fi

container_name="ws_${workspace_user}"
key_path="/home/dev/.ssh/id_runtime_docker"
preflight_only="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --container-name)
      container_name="${2:-}"
      shift 2
      ;;
    --key-path)
      key_path="${2:-}"
      shift 2
      ;;
    --preflight)
      preflight_only="true"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown argument $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
installer_script="${INSTALL_RESTRICTED_DOCKER_KEY_SCRIPT:-$script_dir/install-restricted-docker-key.sh}"
forced_opts='command="/usr/bin/docker system dial-stdio",no-agent-forwarding,no-port-forwarding,no-pty,no-user-rc,no-X11-forwarding'
runtime_user="devd_${workspace_user}"

run_with_privilege() {
  if [[ $EUID -eq 0 ]]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    echo "error: must run as root or have sudo available to install runtime key" >&2
    exit 1
  fi
}

if [[ ! -x "$installer_script" ]]; then
  echo "error: installer script not executable: $installer_script" >&2
  exit 1
fi

if ! id "$runtime_user" >/dev/null 2>&1; then
  echo "error: runtime user $runtime_user not found" >&2
  exit 1
fi

if [[ "$preflight_only" == "true" ]]; then
  run_with_privilege true
  echo "info: runtime Docker key preflight passed for $workspace_user"
  exit 0
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "error: docker command not found" >&2
  exit 1
fi

if ! docker container inspect "$container_name" >/dev/null 2>&1; then
  echo "error: workspace container not found: $container_name" >&2
  exit 1
fi

key_comment="runtime-docker-${workspace_user}"
quoted_key_path="$(printf '%q' "$key_path")"
quoted_key_dir="$(dirname "$quoted_key_path")"
quoted_key_comment="$(printf '%q' "$key_comment")"
setup_cmd="set -euo pipefail; install -d -m 0700 ${quoted_key_dir}; if [[ ! -f ${quoted_key_path} ]]; then ssh-keygen -q -t ed25519 -N '' -C ${quoted_key_comment} -f ${quoted_key_path} >/dev/null; fi; chmod 0600 ${quoted_key_path}"

docker exec --user dev "$container_name" bash -lc "$setup_cmd"

public_key_file="$(mktemp)"
trap 'rm -f "$public_key_file"' EXIT
docker exec --user dev "$container_name" ssh-keygen -y -f "$key_path" > "$public_key_file"

key_body="$(awk '{print $2}' "$public_key_file")"
if [[ -z "$key_body" ]]; then
  echo "error: invalid public key derived from $key_path" >&2
  exit 1
fi

runtime_home="$(getent passwd "$runtime_user" | cut -d: -f6)"
auth_file="$runtime_home/.ssh/authorized_keys"

key_installed="false"
if run_with_privilege env AUTH_FILE="$auth_file" KEY_BODY="$key_body" FORCED_OPTS="$forced_opts" bash -lc 'if [[ -f "$AUTH_FILE" ]]; then awk -v key_body="$KEY_BODY" -v forced_opts="$FORCED_OPTS" '"'"'$0 ~ ("^" forced_opts " ") {for (i = 1; i <= NF; i++) if ($i ~ /^(ssh-(rsa|ed25519)|ecdsa-sha2-nistp(256|384|521))$/ && (i + 1) <= NF && $(i + 1) == key_body) found = 1} END {exit found ? 0 : 1}'"'"' "$AUTH_FILE"; else exit 1; fi'; then
  key_installed="true"
fi

if [[ "$key_installed" == "false" ]]; then
  run_with_privilege "$installer_script" "$workspace_user" "$public_key_file"
fi

echo "info: ensured runtime Docker key for $workspace_user in $container_name"
