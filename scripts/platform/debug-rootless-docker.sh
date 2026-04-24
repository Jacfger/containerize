#!/usr/bin/env bash
set -uo pipefail

usage() {
  cat <<'EOF'
Usage:
  debug-rootless-docker.sh <workspace-user>
  debug-rootless-docker.sh --workspace-user <workspace-user>

Runs root-required diagnostics for the per-user rootless Docker setup flow and
writes a full log to /tmp.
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

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
create_script="$repo_root/scripts/platform/create-runtime-user.sh"
setup_script="$repo_root/scripts/platform/setup-rootless-docker.sh"
runtime_user="devd_${workspace_user}"
runtime_home="$(getent passwd "$runtime_user" | cut -d: -f6 2>/dev/null || true)"
timestamp="$(date +%Y%m%dT%H%M%S)"
log_file="/tmp/rootless-debug-${workspace_user}-${timestamp}.log"

exec > >(tee -a "$log_file") 2>&1

section() {
  printf '\n===== %s =====\n' "$1"
}

run() {
  local description="$1"
  shift
  section "$description"
  printf '+'
  printf ' %q' "$@"
  printf '\n'
  "$@"
  local status=$?
  printf '[exit=%s]\n' "$status"
  return 0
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

as_runtime_user() {
  local command="$1"
  if command -v sudo >/dev/null 2>&1; then
    sudo -iu "$runtime_user" bash -lc "$command"
  else
    runuser -l "$runtime_user" -c "$command"
  fi
}

run_runtime_shell() {
  local description="$1"
  local command="$2"
  section "$description"
  printf '+ as %s bash -lc %q\n' "$runtime_user" "$command"
  as_runtime_user "$command"
  local status=$?
  printf '[exit=%s]\n' "$status"
  return 0
}

printf 'log_file=<%s>\n' "$log_file"
printf 'repo_root=<%s>\n' "$repo_root"
printf 'workspace_user=<%s>\n' "$workspace_user"
printf 'runtime_user=<%s>\n' "$runtime_user"
printf 'runtime_home=<%s>\n' "$runtime_home"

run "Host identity" date
run "Kernel and distro" uname -a
run "Current user" id
run "Script files" ls -l "$create_script" "$setup_script"
run "Script timestamps" stat -c '%n %s %y' "$create_script" "$setup_script"
run "Script hashes" sha256sum "$create_script" "$setup_script"

run_shell "Current setup script excerpt" \
  "nl -ba $(printf '%q' "$setup_script") | sed -n '70,108p'"

run_shell "Old patterns that should be absent" \
  "grep -n 'install -d -m 0700 \"\\\$XDG_RUNTIME_DIR\"\\|dockerd-rootless-setuptool.sh install || true' $(printf '%q' "$setup_script") || true"

run "Runtime passwd entry" getent passwd "$runtime_user"

if [[ -n "$runtime_home" ]]; then
  run "Path traversal to runtime home" namei -l "$runtime_home"
  run_shell "Runtime path permissions" \
    "ls -ld /srv/dev-runtime $(printf '%q' "$runtime_home") $(printf '%q' "$runtime_home/.docker") $(printf '%q' "$runtime_home/.docker/run") 2>/dev/null || true"
else
  section "Runtime path checks"
  echo "runtime home is empty; skipping path checks"
  echo "[exit=0]"
fi

run "Init process" ps -p 1 -o pid=,comm=
run_shell "systemctl/loginctl paths" 'command -v systemctl || true; command -v loginctl || true'
run "loginctl show-user" loginctl show-user "$runtime_user" -p Name -p UID -p GID -p Linger -p RuntimePath -p State
run "loginctl user-status" loginctl user-status "$runtime_user"

run_runtime_shell "Runtime login shell environment" 'set +e; id; pwd; printf "HOME=<%s>\n" "$HOME"; printf "XDG_RUNTIME_DIR=<%s>\n" "${XDG_RUNTIME_DIR-}"; printf "PATH=<%s>\n" "$PATH"; command -v dockerd-rootless.sh; command -v dockerd-rootless-setuptool.sh; systemctl --user show-environment; printf "systemctl_exit=<%s>\n" "$?"'

run_runtime_shell "Exact upstream rootless installer" 'set -euxo pipefail; dockerd-rootless-setuptool.sh install'

if [[ -n "$runtime_home" ]]; then
  manual_runtime_dir="$runtime_home/.docker/run"
  manual_log_file="$runtime_home/.docker/dockerd.log"
  manual_cmd='set -euxo pipefail; export HOME='"$(printf '%q' "$runtime_home")"'; export XDG_RUNTIME_DIR='"$(printf '%q' "$manual_runtime_dir")"'; printf "HOME=<%s>\n" "$HOME"; printf "XDG_RUNTIME_DIR=<%s>\n" "$XDG_RUNTIME_DIR"; mkdir -pv -- "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"; if [[ ! -S "$XDG_RUNTIME_DIR/docker.sock" ]]; then nohup dockerd-rootless.sh >'"$(printf '%q' "$manual_log_file")"' 2>&1 & fi; ls -ld "$HOME" "$HOME/.docker" "$XDG_RUNTIME_DIR"'
  verify_cmd='set -euxo pipefail; export HOME='"$(printf '%q' "$runtime_home")"'; export XDG_RUNTIME_DIR='"$(printf '%q' "$manual_runtime_dir")"'; export DOCKER_HOST=unix://'"$manual_runtime_dir"'/docker.sock; printf "DOCKER_HOST=<%s>\n" "$DOCKER_HOST"; docker info'

  section "Exact manual fallback command"
  printf '%s\n' "$manual_cmd"
  as_runtime_user "$manual_cmd"
  printf '[exit=%s]\n' "$?"

  run_runtime_shell "Manual dockerd log" "[ -f $(printf '%q' "$manual_log_file") ] && sed -n '1,200p' $(printf '%q' "$manual_log_file") || true"

  section "Exact manual verify command"
  printf '%s\n' "$verify_cmd"
  as_runtime_user "$verify_cmd"
  printf '[exit=%s]\n' "$?"
else
  section "Manual mode checks"
  echo "runtime home is empty; skipping manual mode checks"
  echo "[exit=0]"
fi

run_shell "Re-run create-runtime-user with xtrace" \
  "export PS4='+(\${LINENO}): '; bash -x $(printf '%q' "$create_script") $(printf '%q' "$workspace_user") 2>&1 || true"

run_shell "Permissions after create-runtime-user" \
  "namei -l $(printf '%q' "$runtime_home") ; ls -ld /srv/dev-runtime $(printf '%q' "$runtime_home") 2>/dev/null || true"

run_shell "Re-run full setup-rootless-docker with xtrace" \
  "export PS4='+(\${LINENO}): '; bash -x $(printf '%q' "$setup_script") $(printf '%q' "$workspace_user") 2>&1 || true"

section "Done"
printf 'Saved log to %s\n' "$log_file"
