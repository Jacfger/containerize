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

as_runtime_user() {
  local cmd="$1"
  if command -v sudo >/dev/null 2>&1; then
    sudo -iu "$runtime_user" bash -lc "$cmd"
  else
    runuser -l "$runtime_user" -c "$cmd"
  fi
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

setup_cmd='dockerd-rootless-setuptool.sh install || true; systemctl --user daemon-reload; systemctl --user enable --now docker'
as_runtime_user "$setup_cmd"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
limits_src="$repo_root/infra/systemd/user/docker.service.d/limits.conf"
if [[ -f "$limits_src" ]]; then
  install -D -m 0644 "$limits_src" /etc/systemd/user/docker.service.d/limits.conf
  as_runtime_user "systemctl --user daemon-reload; systemctl --user restart docker"
fi

uid_value="$(id -u "$runtime_user")"
verify_cmd='export XDG_RUNTIME_DIR=/run/user/'"$uid_value"'; export DOCKER_HOST=unix:///run/user/'"$uid_value"'/docker.sock; docker info 2>/dev/null || true'
info_output="$(as_runtime_user "$verify_cmd")"

if [[ "$info_output" != *"rootless"* ]]; then
  echo "error: docker info output for $runtime_user did not confirm rootless mode" >&2
  exit 1
fi

echo "info: rootless Docker ready for $runtime_user"
