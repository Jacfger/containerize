#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: collect-docker-events.sh [--output <path>] [--since <value>] [--until <value>]

Streams Docker daemon events to a newline-delimited JSON log file.
EOF
}

output_file="${HOME}/.local/share/dev-runtime/docker-events.log"
since_value=""
until_value=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output)
      output_file="${2:-}"
      shift 2
      ;;
    --since)
      since_value="${2:-}"
      shift 2
      ;;
    --until)
      until_value="${2:-}"
      shift 2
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

install -d -m 0750 "$(dirname "$output_file")"

event_cmd=(docker events --format '{{json .}}')

if [[ -n "$since_value" ]]; then
  event_cmd+=(--since "$since_value")
fi

if [[ -n "$until_value" ]]; then
  event_cmd+=(--until "$until_value")
fi

echo "info: writing docker events to $output_file"
"${event_cmd[@]}" >> "$output_file"
