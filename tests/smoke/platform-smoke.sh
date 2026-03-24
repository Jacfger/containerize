#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  platform-smoke.sh --workspace-user <user> --gateway <host> --runtime-host <host> [options]

Options:
  --runtime-user <user>         Runtime account (default: devd_<workspace-user>)
  --workspace-container <name>  Container name for restart persistence check
  --skip-persistence            Skip restart + file persistence check

Example:
  platform-smoke.sh --workspace-user alice --gateway gateway.internal --runtime-host docker-host.internal --workspace-container ws_alice
EOF
}

workspace_user=""
gateway_host=""
runtime_host=""
runtime_user=""
workspace_container=""
skip_persistence="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --workspace-user)
      workspace_user="${2:-}"
      shift 2
      ;;
    --gateway)
      gateway_host="${2:-}"
      shift 2
      ;;
    --runtime-host)
      runtime_host="${2:-}"
      shift 2
      ;;
    --runtime-user)
      runtime_user="${2:-}"
      shift 2
      ;;
    --workspace-container)
      workspace_container="${2:-}"
      shift 2
      ;;
    --skip-persistence)
      skip_persistence="true"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown argument '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -z "$workspace_user" || -z "$gateway_host" || -z "$runtime_host" ]]; then
  usage >&2
  exit 1
fi

if [[ -z "$runtime_user" ]]; then
  runtime_user="devd_${workspace_user}"
fi

ssh_opts=(-o BatchMode=yes -o ConnectTimeout=10)
workspace_target="${workspace_user}@${gateway_host}"
runtime_target="${runtime_user}@${runtime_host}"

check() {
  local description="$1"
  local command="$2"
  if eval "$command"; then
    echo "pass: ${description}"
  else
    echo "fail: ${description}" >&2
    exit 1
  fi
}

check "workspace login" "ssh ${ssh_opts[*]} ${workspace_target} 'id -un >/dev/null'"
check "container-local sudo" "ssh ${ssh_opts[*]} ${workspace_target} 'sudo -n id -u | grep -qx 0'"
check "docker socket absent in workspace" "ssh ${ssh_opts[*]} ${workspace_target} 'test ! -S /var/run/docker.sock'"
check "docker-outside-of-docker hello-world" "ssh ${ssh_opts[*]} ${workspace_target} 'docker run --rm hello-world >/dev/null'"

set +e
ssh ${ssh_opts[*]} "$runtime_target" id >/dev/null 2>&1
runtime_shell_result=$?
set -e
if [[ $runtime_shell_result -eq 0 ]]; then
  echo "fail: runtime account unexpectedly has interactive shell" >&2
  exit 1
fi
echo "pass: runtime account shell access blocked"

if [[ "$skip_persistence" == "false" ]]; then
  token="platform-smoke-$(date +%s)"
  check "write persistence marker" "ssh ${ssh_opts[*]} ${workspace_target} 'printf %s ${token} > /home/dev/.platform-smoke-token'"

  if [[ -n "$workspace_container" ]]; then
    check "restart workspace container" "docker restart ${workspace_container} >/dev/null"
    check "persistence marker survives restart" "ssh ${ssh_opts[*]} ${workspace_target} 'grep -qx ${token} /home/dev/.platform-smoke-token'"
  else
    echo "warn: --workspace-container not provided; skipping restart validation"
  fi
fi

echo "ok: platform smoke checks passed"
