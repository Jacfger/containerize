#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: audit-policy-violations.sh [--report-only]

Scans running containers for forbidden runtime patterns and optionally stops violators.
EOF
}

report_only="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --report-only)
      report_only="true"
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

if ! command -v docker >/dev/null 2>&1; then
  echo "error: docker command not found" >&2
  exit 127
fi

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

violations=0
container_ids="$(docker ps -q)"

if [[ -z "$container_ids" ]]; then
  echo "info: no running containers"
  exit 0
fi

while IFS= read -r cid; do
  [[ -z "$cid" ]] && continue
  inspect_raw="$(docker inspect --format '{{.HostConfig.Privileged}}|{{.HostConfig.PidMode}}|{{.HostConfig.NetworkMode}}|{{range .Mounts}}{{.Source}}:{{.Destination}}:{{.Type}};{{end}}' "$cid" 2>/dev/null || true)"
  if [[ -z "$inspect_raw" ]]; then
    echo "warn: failed to inspect $cid"
    continue
  fi

  IFS='|' read -r privileged pid_mode network_mode mounts <<< "$inspect_raw"
  reasons=()

  if [[ "$privileged" == "true" ]]; then
    reasons+=("privileged=true")
  fi

  if [[ "$pid_mode" == "host" ]]; then
    reasons+=("pid=host")
  fi

  if [[ "$network_mode" == "host" ]]; then
    reasons+=("network=host")
  fi

  IFS=';' read -r -a mount_entries <<< "$mounts"
  for mount_entry in "${mount_entries[@]}"; do
    [[ -z "$mount_entry" ]] && continue
    source_path="${mount_entry%%:*}"
    if is_sensitive_source "$source_path"; then
      reasons+=("sensitive-bind=${source_path}")
    fi
  done

  if (( ${#reasons[@]} > 0 )); then
    ((violations += 1))
    reason_str="$(IFS=','; printf '%s' "${reasons[*]}")"
    echo "violation: container=$cid reasons=$reason_str"
    if [[ "$report_only" == "false" ]]; then
      docker stop "$cid" >/dev/null 2>&1 || true
      echo "remediation: stopped container $cid"
    fi
  fi
done <<< "$container_ids"

if (( violations > 0 )); then
  if [[ "$report_only" == "true" ]]; then
    echo "summary: detected $violations violating container(s)"
  else
    echo "summary: remediated $violations violating container(s)"
  fi
  exit 2
fi

echo "summary: no policy violations found"
