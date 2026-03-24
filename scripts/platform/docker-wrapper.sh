#!/usr/bin/env bash
set -euo pipefail

REAL_DOCKER_BIN="${REAL_DOCKER_BIN:-/usr/bin/docker}"

if [[ ! -x "$REAL_DOCKER_BIN" ]]; then
  resolved="$(command -v docker || true)"
  if [[ -z "$resolved" ]]; then
    echo "error: docker binary not found" >&2
    exit 127
  fi
  if [[ "$resolved" == "$0" ]]; then
    echo "error: docker wrapper recursion detected" >&2
    exit 127
  fi
  REAL_DOCKER_BIN="$resolved"
fi

fail_policy() {
  local reason="$1"
  echo "policy block: ${reason}" >&2
  exit 64
}

is_sensitive_source() {
  local source="$1"
  case "$source" in
    /|/root|/root/*|/etc|/etc/*|/boot|/boot/*|/var/lib|/var/lib/*|/var/run/docker.sock)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

validate_volume_spec() {
  local spec="$1"
  local src="${spec%%:*}"
  if [[ "$spec" != *":"* ]]; then
    return 0
  fi
  if [[ "$src" == /* ]] && is_sensitive_source "$src"; then
    fail_policy "host bind mount to sensitive source '${src}' is forbidden"
  fi
}

validate_mount_spec() {
  local spec="$1"
  local token
  local src=""

IFS=',' read -r -a fields <<< "$spec"
  for token in "${fields[@]}"; do
    case "$token" in
      src=*|source=*)
        src="${token#*=}"
        ;;
      type=bind)
        ;;
      type=volume)
        return 0
        ;;
    esac
  done

  if [[ -n "$src" ]] && is_sensitive_source "$src"; then
    fail_policy "bind mount source '${src}' is forbidden"
  fi
}

validate_run_create_args() {
  local -a args=("$@")
  local arg
  local next
  local i=0
  while (( i < ${#args[@]} )); do
    arg="${args[$i]}"
    next="${args[$((i + 1))]:-}"
    case "$arg" in
      --privileged|--privileged=*)
        fail_policy "--privileged is forbidden"
        ;;
      --pid=host)
        fail_policy "--pid=host is forbidden"
        ;;
      --pid)
        [[ "$next" == "host" ]] && fail_policy "--pid host is forbidden"
        ;;
      --network=host|--net=host)
        fail_policy "host networking is forbidden"
        ;;
      --network|--net)
        [[ "$next" == "host" ]] && fail_policy "host networking is forbidden"
        ;;
      --volume=*|-v=*)
        validate_volume_spec "${arg#*=}"
        ;;
      --volume|-v)
        [[ -n "$next" ]] && validate_volume_spec "$next"
        ;;
      --mount=*)
        validate_mount_spec "${arg#*=}"
        ;;
      --mount)
        [[ -n "$next" ]] && validate_mount_spec "$next"
        ;;
    esac
    ((i += 1))
  done
}

subcommand="${1:-}"

if [[ "$subcommand" == "run" || "$subcommand" == "create" ]]; then
  validate_run_create_args "$@"
fi

if [[ "${DOCKER_WRAPPER_VALIDATE_ONLY:-0}" == "1" ]]; then
  exit 0
fi

exec "$REAL_DOCKER_BIN" "$@"
