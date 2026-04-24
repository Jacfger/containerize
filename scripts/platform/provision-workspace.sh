#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  provision-workspace.sh up <workspace-user> --authorized-keys <path> [--ssh-port <port>] [--image <image>]
  provision-workspace.sh start <workspace-user>
  provision-workspace.sh stop <workspace-user>
  provision-workspace.sh status <workspace-user>
  provision-workspace.sh remove <workspace-user> [--purge]

Notes:
  - Never mounts host docker.sock.
  - Never runs workspace in privileged mode.
  - remove keeps home volume by default; use --purge to delete it.
EOF
}

if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -lt 2 ]]; then
  usage >&2
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "error: docker command not found" >&2
  exit 1
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ensure_runtime_key_script="$script_dir/ensure-runtime-docker-key.sh"

action="$1"
workspace_user="$2"
shift 2

if [[ ! "$workspace_user" =~ ^[a-z][a-z0-9_-]*$ ]]; then
  echo "error: workspace-user must match ^[a-z][a-z0-9_-]*$" >&2
  exit 1
fi

container_name="ws_${workspace_user}"
home_volume="${container_name}_home"
image="workspace:latest"
ssh_port="2222"
authorized_keys=""
purge="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --image)
      image="${2:-}"
      shift 2
      ;;
    --ssh-port)
      ssh_port="${2:-}"
      shift 2
      ;;
    --authorized-keys)
      authorized_keys="${2:-}"
      shift 2
      ;;
    --purge)
      purge="true"
      shift
      ;;
    *)
      echo "error: unknown argument $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

container_exists() {
  docker container inspect "$container_name" >/dev/null 2>&1
}

container_running() {
  [[ "$(docker inspect --format '{{.State.Running}}' "$container_name" 2>/dev/null)" == "true" ]]
}

case "$action" in
  up)
    if [[ -z "$authorized_keys" || ! -f "$authorized_keys" ]]; then
      echo "error: --authorized-keys <path> is required for up" >&2
      exit 1
    fi

    "$ensure_runtime_key_script" "$workspace_user" --preflight

    docker volume create "$home_volume" >/dev/null

    existing_container="false"
    existing_container_running="false"

    if container_exists; then
      existing_container="true"
      if container_running; then
        existing_container_running="true"
        "$ensure_runtime_key_script" "$workspace_user" --container-name "$container_name"
      fi
      docker rm -f "$container_name" >/dev/null
    fi

    docker run -d \
      --name "$container_name" \
      --hostname "$container_name" \
      --restart unless-stopped \
      --security-opt no-new-privileges:true \
      -e AUTHORIZED_KEYS_FILE=/run/secrets/authorized_keys \
      -v "$home_volume:/home/dev" \
      -v "$authorized_keys:/run/secrets/authorized_keys:ro" \
      -p "127.0.0.1:${ssh_port}:22" \
      "$image" >/dev/null

    if [[ "$existing_container_running" == "false" ]] && ! "$ensure_runtime_key_script" "$workspace_user" --container-name "$container_name"; then
      docker rm -f "$container_name" >/dev/null 2>&1 || true
      echo "error: failed to ensure runtime Docker SSH key; removed $container_name" >&2
      exit 1
    fi

    echo "info: workspace $container_name is running"
    echo "info: home volume $home_volume preserved across restarts"
    echo "info: runtime Docker SSH key ensured for devd_${workspace_user}"
    ;;

  start)
    docker start "$container_name" >/dev/null
    echo "info: started $container_name"
    ;;

  stop)
    docker stop "$container_name" >/dev/null
    echo "info: stopped $container_name"
    ;;

  status)
    docker ps -a --filter "name=^/${container_name}$" --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}'
    docker volume inspect "$home_volume" >/dev/null 2>&1 && echo "info: volume $home_volume exists"
    ;;

  remove)
    if container_exists; then
      docker rm -f "$container_name" >/dev/null
      echo "info: removed container $container_name"
    else
      echo "info: container $container_name already absent"
    fi

    if [[ "$purge" == "true" ]]; then
      docker volume rm "$home_volume" >/dev/null 2>&1 || true
      echo "info: purged volume $home_volume"
    else
      echo "info: preserved volume $home_volume (use --purge to remove)"
    fi
    ;;

  *)
    echo "error: unknown action '$action'" >&2
    usage >&2
    exit 1
    ;;
esac
