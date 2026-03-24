#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: backup-homes.sh [--source-root <path>] [--output-root <path>] [--runtime-user <devd_user>] [--retention-days <days>]

Backs up runtime homes as timestamped tarballs.
EOF
}

source_root="/srv/dev-runtime"
output_root="/srv/dev-runtime-backups"
runtime_user=""
retention_days="14"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --source-root)
      source_root="${2:-}"
      shift 2
      ;;
    --output-root)
      output_root="${2:-}"
      shift 2
      ;;
    --runtime-user)
      runtime_user="${2:-}"
      shift 2
      ;;
    --retention-days)
      retention_days="${2:-}"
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

if [[ ! -d "$source_root" ]]; then
  echo "error: source root not found: $source_root" >&2
  exit 1
fi

install -d -m 0750 "$output_root"

timestamp="$(date +%Y%m%d-%H%M%S)"
backed_up=0

backup_one() {
  local user_name="$1"
  local home_path="$source_root/$user_name"
  local out_dir="$output_root/$user_name"
  local out_file="$out_dir/${user_name}-${timestamp}.tgz"

  [[ -d "$home_path" ]] || return 0
  install -d -m 0750 "$out_dir"
  tar -C "$source_root" -czf "$out_file" "$user_name"
  echo "backup: $home_path -> $out_file"
}

if [[ -n "$runtime_user" ]]; then
  backup_one "$runtime_user"
  backed_up=1
else
  while IFS= read -r candidate; do
    [[ -z "$candidate" ]] && continue
    backup_one "$candidate"
    backed_up=1
  done < <(find "$source_root" -mindepth 1 -maxdepth 1 -type d -name 'devd_*' -printf '%f\n' | sort)
fi

if [[ $backed_up -eq 0 ]]; then
  echo "info: no runtime homes found under $source_root"
fi

find "$output_root" -type f -name '*.tgz' -mtime "+${retention_days}" -delete
echo "info: retention cleanup complete (> ${retention_days} days removed)"
