#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  manage-workspace-authorized-keys.sh append <workspace-user> (--public-key <key> | --public-key-file <path>)
  manage-workspace-authorized-keys.sh replace <workspace-user> (--public-key <key> | --public-key-file <path>)

Appends or replaces SSH public keys in /home/dev/.ssh/authorized_keys for a running workspace.
EOF
}

if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -lt 4 ]]; then
  usage >&2
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "error: docker command not found" >&2
  exit 1
fi

action="$1"
workspace_user="$2"
shift 2

case "$action" in
  append|replace)
    ;;
  *)
    echo "error: action must be append or replace" >&2
    usage >&2
    exit 1
    ;;
esac

if [[ ! "$workspace_user" =~ ^[a-z][a-z0-9_-]*$ ]]; then
  echo "error: workspace-user must match ^[a-z][a-z0-9_-]*$" >&2
  exit 1
fi

public_key=""
public_key_file=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --public-key)
      public_key="${2:-}"
      shift 2
      ;;
    --public-key-file)
      public_key_file="${2:-}"
      shift 2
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

if [[ -n "$public_key" && -n "$public_key_file" ]]; then
  echo "error: provide either --public-key or --public-key-file, not both" >&2
  exit 1
fi

if [[ -z "$public_key" && -z "$public_key_file" ]]; then
  echo "error: one of --public-key or --public-key-file is required" >&2
  exit 1
fi

if [[ -n "$public_key_file" ]]; then
  if [[ ! -f "$public_key_file" ]]; then
    echo "error: public key file not found: $public_key_file" >&2
    exit 1
  fi
  public_key="$(tr -d '\r' < "$public_key_file")"
fi

if [[ -z "$public_key" ]]; then
  echo "error: public key content is empty" >&2
  exit 1
fi

container_name="ws_${workspace_user}"
if ! docker container inspect "$container_name" >/dev/null 2>&1; then
  echo "error: workspace container not found: $container_name" >&2
  exit 1
fi

docker exec -i "$container_name" /bin/sh -c '
set -eu
action="$1"
auth_dir=/home/dev/.ssh
auth_file="$auth_dir/authorized_keys"
input_file="$(mktemp)"
trap "rm -f \"$input_file\"" EXIT

cat > "$input_file"
install -d -m 0700 -o dev -g dev "$auth_dir"

if [ "$action" = replace ]; then
  install -m 0600 -o dev -g dev "$input_file" "$auth_file"
  exit 0
fi

touch "$auth_file"
chown dev:dev "$auth_file"
chmod 0600 "$auth_file"

if [ -s "$auth_file" ]; then
  last_char="$(tail -c 1 "$auth_file" || true)"
  if [ -n "$last_char" ]; then
    printf "\n" >> "$auth_file"
  fi
fi

cat "$input_file" >> "$auth_file"
last_char="$(tail -c 1 "$auth_file" || true)"
if [ -n "$last_char" ]; then
  printf "\n" >> "$auth_file"
fi

chown dev:dev "$auth_file"
chmod 0600 "$auth_file"
' sh "$action" <<<"$public_key"

echo "info: updated authorized_keys for $container_name ($action)"
