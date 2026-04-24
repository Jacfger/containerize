#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: setup-rootless-docker.sh <workspace-user>

Installs and enables per-user rootless Docker daemon for runtime account devd_<workspace-user>.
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
if ! id "$runtime_user" >/dev/null 2>&1; then
  echo "error: runtime user $runtime_user not found; run create-runtime-user.sh first" >&2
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

as_runtime_user() {
  local cmd="$1"
  if command -v sudo >/dev/null 2>&1; then
    sudo -u "$runtime_user" env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" bash -lc "$cmd"
  else
    runuser -u "$runtime_user" -- env HOME="$runtime_home" XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$runtime_bus_address" bash -lc "$cmd"
  fi
}

user_systemd_ready() {
  as_runtime_user 'systemctl --user show-environment >/dev/null 2>&1'
}

if command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y uidmap slirp4netns fuse-overlayfs dbus-user-session
  if apt-cache show docker-ce-rootless-extras >/dev/null 2>&1; then
    apt-get install -y docker-ce-rootless-extras
  fi
fi

if ! command -v dockerd-rootless-setuptool.sh >/dev/null 2>&1; then
  echo "error: dockerd-rootless-setuptool.sh not found; install docker rootless extras" >&2
  exit 1
fi

loginctl enable-linger "$runtime_user"

as_runtime_user 'set -euo pipefail; dockerd-rootless-setuptool.sh install'

systemd_available="false"
if user_systemd_ready; then
  systemd_available="true"
  as_runtime_user 'set -euo pipefail; systemctl --user daemon-reload; systemctl --user enable --now docker'
else
  manual_runtime_dir="$runtime_home/.docker/run"
  manual_log_file="$runtime_home/.docker/dockerd.log"
  manual_start_cmd='set -euo pipefail; export HOME='"$(printf '%q' "$runtime_home")"'; export XDG_RUNTIME_DIR='"$(printf '%q' "$manual_runtime_dir")"'; mkdir -p -- "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"; if [[ ! -S "$XDG_RUNTIME_DIR/docker.sock" ]]; then nohup dockerd-rootless.sh >'"$(printf '%q' "$manual_log_file")"' 2>&1 & fi'
  as_runtime_user "$manual_start_cmd"
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
limits_src="$repo_root/infra/systemd/user/docker.service.d/limits.conf"
if [[ "$systemd_available" == "true" && -f "$limits_src" ]]; then
  install -D -m 0644 "$limits_src" /etc/systemd/user/docker.service.d/limits.conf
  as_runtime_user 'set -euo pipefail; systemctl --user daemon-reload; systemctl --user restart docker'
fi

if [[ "$systemd_available" == "true" ]]; then
  verify_cmd='set -euo pipefail; export XDG_RUNTIME_DIR='"$(printf '%q' "$runtime_dir")"'; export DOCKER_HOST=unix://'"$runtime_dir"'/docker.sock; docker info 2>/dev/null'
else
  verify_cmd='set -euo pipefail; export HOME='"$(printf '%q' "$runtime_home")"'; export XDG_RUNTIME_DIR='"$(printf '%q' "$manual_runtime_dir")"'; export DOCKER_HOST=unix://'"$manual_runtime_dir"'/docker.sock; docker info 2>/dev/null'
fi
info_output="$(as_runtime_user "$verify_cmd")"

if [[ "$info_output" != *"rootless"* ]]; then
  echo "error: docker info output for $runtime_user did not confirm rootless mode" >&2
  exit 1
fi

echo "info: rootless Docker ready for $runtime_user"
