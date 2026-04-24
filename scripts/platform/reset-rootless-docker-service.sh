#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  reset-rootless-docker-service.sh <workspace-user>
  reset-rootless-docker-service.sh --workspace-user <workspace-user>

Stops stale per-user rootless Docker processes for devd_<workspace-user> and
restarts the user docker.service with explicit runtime env.
EOF
}

workspace_user=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --workspace-user)
      workspace_user="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      if [[ -z "$workspace_user" ]]; then
        workspace_user="$1"
        shift
      else
        echo "error: unexpected argument '$1'" >&2
        usage >&2
        exit 1
      fi
      ;;
  esac
done

if [[ -z "$workspace_user" ]]; then
  usage >&2
  exit 1
fi

if [[ $EUID -ne 0 ]]; then
  echo "error: must run as root" >&2
  exit 1
fi

if [[ ! "$workspace_user" =~ ^[a-z][a-z0-9_-]*$ ]]; then
  echo "error: workspace-user must match ^[a-z][a-z0-9_-]*$" >&2
  exit 1
fi

runtime_user="devd_${workspace_user}"
if ! id "$runtime_user" >/dev/null 2>&1; then
  echo "error: runtime user $runtime_user not found" >&2
  exit 1
fi

runtime_home="$(getent passwd "$runtime_user" | cut -d: -f6)"
if [[ -z "$runtime_home" || ! -d "$runtime_home" ]]; then
  echo "error: runtime home for $runtime_user is missing" >&2
  exit 1
fi

runtime_uid="$(id -u "$runtime_user")"
runtime_dir="/run/user/$runtime_uid"
runtime_bus_address="unix:path=$runtime_dir/bus"

section() {
  printf '\n===== %s =====\n' "$1"
}

section "Stop stale rootless Docker processes"
pkill -u "$runtime_user" -x rootlesskit || true
pkill -u "$runtime_user" -f 'dockerd-rootless\.sh' || true
pkill -u "$runtime_user" -x dockerd || true
pkill -u "$runtime_user" -x containerd || true
sleep 1

section "Remaining matching processes"
ps -eo pid,user,cmd | rg "$runtime_user|dockerd|containerd" || true

section "Restart user docker.service"
if ! sudo -u "$runtime_user" env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" systemctl --user restart docker; then
  section "docker.service status"
  sudo -u "$runtime_user" env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" systemctl --user status docker.service --no-pager -l || true
  section "docker.service journal"
  sudo -u "$runtime_user" env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" journalctl --user -u docker.service -n 200 --no-pager || true
  exit 1
fi

section "docker.service status"
sudo -u "$runtime_user" env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" systemctl --user status docker.service --no-pager -l
