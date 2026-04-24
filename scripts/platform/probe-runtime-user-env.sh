#!/usr/bin/env bash
set -uo pipefail

usage() {
  cat <<'EOF'
Usage:
  probe-runtime-user-env.sh <workspace-user>
  probe-runtime-user-env.sh --workspace-user <workspace-user>

Runs focused root-required probes for runtime-user environment propagation and
user systemd access. Writes a full log to /tmp.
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
bus_address="unix:path=$runtime_dir/bus"
timestamp="$(date +%Y%m%dT%H%M%S)"
log_file="/tmp/probe-runtime-user-env-${workspace_user}-${timestamp}.log"

exec > >(tee -a "$log_file") 2>&1

section() {
  printf '\n===== %s =====\n' "$1"
}

run_shell() {
  local description="$1"
  local command="$2"
  section "$description"
  printf '+ bash -lc %q\n' "$command"
  bash -lc "$command"
  local status=$?
  printf '[exit=%s]\n' "$status"
  return 0
}

printf 'log_file=<%s>\n' "$log_file"
printf 'workspace_user=<%s>\n' "$workspace_user"
printf 'runtime_user=<%s>\n' "$runtime_user"
printf 'runtime_home=<%s>\n' "$runtime_home"
printf 'runtime_uid=<%s>\n' "$runtime_uid"
printf 'runtime_dir=<%s>\n' "$runtime_dir"
printf 'bus_address=<%s>\n' "$bus_address"

run_shell "sudo -iu baseline" \
  "sudo -iu $(printf '%q' "$runtime_user") bash -lc 'set -x; printf \"HOME=<%s>\\n\" \"\$HOME\"; printf \"XDG_RUNTIME_DIR=<%s>\\n\" \"\${XDG_RUNTIME_DIR-}\"; systemctl --user show-environment'"

run_shell "sudo -iu export probe" \
  "sudo -iu $(printf '%q' "$runtime_user") bash -lc 'set -x; export FOO=bar; export XDG_RUNTIME_DIR=/tmp/xdg-probe; export DOCKER_HOST=unix:///tmp/docker-probe.sock; declare -p FOO XDG_RUNTIME_DIR DOCKER_HOST; printf \"FOO=<%s>\\n\" \"\$FOO\"; printf \"XDG_RUNTIME_DIR=<%s>\\n\" \"\$XDG_RUNTIME_DIR\"; printf \"DOCKER_HOST=<%s>\\n\" \"\$DOCKER_HOST\"'"

run_shell "sudo -u with explicit runtime env" \
  "sudo -u $(printf '%q' "$runtime_user") env HOME=$(printf '%q' "$runtime_home") XDG_RUNTIME_DIR=$(printf '%q' "$runtime_dir") DBUS_SESSION_BUS_ADDRESS=$(printf '%q' "$bus_address") bash -lc 'set -x; printf \"HOME=<%s>\\n\" \"\$HOME\"; printf \"XDG_RUNTIME_DIR=<%s>\\n\" \"\$XDG_RUNTIME_DIR\"; printf \"DBUS_SESSION_BUS_ADDRESS=<%s>\\n\" \"\$DBUS_SESSION_BUS_ADDRESS\"; systemctl --user show-environment | sed -n \"1,20p\"'"

run_shell "runuser with explicit runtime env" \
  "runuser -u $(printf '%q' "$runtime_user") -- env HOME=$(printf '%q' "$runtime_home") XDG_RUNTIME_DIR=$(printf '%q' "$runtime_dir") DBUS_SESSION_BUS_ADDRESS=$(printf '%q' "$bus_address") bash -lc 'set -x; printf \"HOME=<%s>\\n\" \"\$HOME\"; printf \"XDG_RUNTIME_DIR=<%s>\\n\" \"\$XDG_RUNTIME_DIR\"; printf \"DBUS_SESSION_BUS_ADDRESS=<%s>\\n\" \"\$DBUS_SESSION_BUS_ADDRESS\"; systemctl --user show-environment | sed -n \"1,20p\"'"

section "Done"
printf 'Saved log to %s\n' "$log_file"
