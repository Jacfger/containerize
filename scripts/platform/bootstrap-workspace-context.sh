#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  bootstrap-workspace-context.sh --runtime-user <workspace-user> --host <docker-host>
      [--workspace-user <user>] [--context-name <name>] [--private-key-file <path>] [--private-key-path <path>]

Example:
  bootstrap-workspace-context.sh --runtime-user alice --host docker-host.internal \
      --private-key-file /tmp/id_runtime_docker
EOF
}

workspace_user="${USER:-dev}"
runtime_user=""
host=""
context_name="host-rootless"
private_key_file=""
private_key_path=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --workspace-user)
      workspace_user="${2:-}"
      shift 2
      ;;
    --runtime-user)
      runtime_user="${2:-}"
      shift 2
      ;;
    --host)
      host="${2:-}"
      shift 2
      ;;
    --context-name)
      context_name="${2:-}"
      shift 2
      ;;
    --private-key-file)
      private_key_file="${2:-}"
      shift 2
      ;;
    --private-key-path)
      private_key_path="${2:-}"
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

if [[ -z "$runtime_user" || -z "$host" ]]; then
  usage >&2
  exit 1
fi

if [[ -z "$private_key_path" ]]; then
  private_key_path="$HOME/.ssh/id_runtime_docker"
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "error: docker CLI not found" >&2
  exit 1
fi

if ! command -v ssh >/dev/null 2>&1; then
  echo "error: ssh client not found" >&2
  exit 1
fi

runtime_account="devd_${runtime_user}"
ssh_alias="runtime-${runtime_user}-docker"

install -d -m 0700 "$HOME/.ssh"

if [[ -n "$private_key_file" ]]; then
  if [[ ! -f "$private_key_file" ]]; then
    echo "error: private key file not found: $private_key_file" >&2
    exit 1
  fi
  install -m 0600 "$private_key_file" "$private_key_path"
fi

if [[ ! -f "$private_key_path" ]]; then
  echo "error: private key missing at $private_key_path; provide --private-key-file" >&2
  exit 1
fi

ssh_config="$HOME/.ssh/config"
if [[ ! -f "$ssh_config" ]] || ! grep -q "^Host ${ssh_alias}$" "$ssh_config"; then
  {
    echo "Host ${ssh_alias}"
    echo "  HostName ${host}"
    echo "  User ${runtime_account}"
    echo "  IdentityFile ${private_key_path}"
    echo "  IdentitiesOnly yes"
    echo "  StrictHostKeyChecking accept-new"
    echo "  UserKnownHostsFile ~/.ssh/known_hosts"
  } >> "$ssh_config"
  chmod 0600 "$ssh_config"
fi

if docker context inspect "$context_name" >/dev/null 2>&1; then
  docker context rm -f "$context_name" >/dev/null
fi

docker context create "$context_name" --docker "host=ssh://${runtime_account}@${ssh_alias}"
docker context use "$context_name" >/dev/null

if ! docker --context "$context_name" version >/dev/null 2>&1; then
  echo "error: docker context created but verification failed" >&2
  exit 1
fi

echo "info: docker context '$context_name' configured for ${workspace_user}"
echo "info: active context is now '$context_name'"
