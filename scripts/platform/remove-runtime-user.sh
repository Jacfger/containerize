#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: remove-runtime-user.sh <workspace-user> [--archive-root <path>] [--retention-days <days>] [--purge-now]

Default behavior:
  1) disables runtime login
  2) archives runtime home
  3) leaves account present until retention window decision

Flags:
  --archive-root <path>   Archive destination (default: /srv/dev-runtime-archive)
  --retention-days <days> Metadata-only retention hint (default: 30)
  --purge-now             Remove account and home immediately after archive
EOF
}

if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -lt 1 ]]; then
  usage >&2
  exit 1
fi

if [[ $EUID -ne 0 ]]; then
  echo "error: must run as root" >&2
  exit 1
fi

workspace_user="$1"
shift

if [[ ! "$workspace_user" =~ ^[a-z][a-z0-9_-]*$ ]]; then
  echo "error: workspace-user must match ^[a-z][a-z0-9_-]*$" >&2
  exit 1
fi

archive_root="/srv/dev-runtime-archive"
retention_days="30"
purge_now="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --archive-root)
      archive_root="${2:-}"
      shift 2
      ;;
    --retention-days)
      retention_days="${2:-}"
      shift 2
      ;;
    --purge-now)
      purge_now="true"
      shift
      ;;
    *)
      echo "error: unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

runtime_user="devd_${workspace_user}"

if ! id "$runtime_user" >/dev/null 2>&1; then
  echo "info: runtime account $runtime_user does not exist, nothing to do"
  exit 0
fi

runtime_home="$(getent passwd "$runtime_user" | cut -d: -f6)"
timestamp="$(date +%Y%m%d-%H%M%S)"
archive_dir="$archive_root/$runtime_user"
archive_file="$archive_dir/${runtime_user}-home-${timestamp}.tgz"
manifest_file="$archive_dir/manifest-${timestamp}.txt"

usermod --expiredate 1 "$runtime_user" || true
passwd -l "$runtime_user" >/dev/null 2>&1 || true
if [[ -x /usr/sbin/nologin ]]; then
  usermod --shell /usr/sbin/nologin "$runtime_user" || true
fi

install -d -m 0750 "$archive_dir"

if [[ -d "$runtime_home" ]]; then
  tar -C "$(dirname "$runtime_home")" -czf "$archive_file" "$(basename "$runtime_home")"
  echo "info: archived $runtime_home to $archive_file"
else
  echo "info: runtime home $runtime_home not present; skipping tar archive"
fi

{
  echo "runtime_user=$runtime_user"
  echo "workspace_user=$workspace_user"
  echo "runtime_home=$runtime_home"
  echo "archive_file=$archive_file"
  echo "retention_days=$retention_days"
  echo "purge_now=$purge_now"
  echo "recorded_at=$(date -Is)"
} > "$manifest_file"

if [[ "$purge_now" == "true" ]]; then
  loginctl disable-linger "$runtime_user" >/dev/null 2>&1 || true
  pkill -u "$runtime_user" >/dev/null 2>&1 || true
  userdel -r "$runtime_user" >/dev/null 2>&1 || userdel "$runtime_user" >/dev/null 2>&1 || true
  echo "info: purged runtime account $runtime_user"
else
  echo "info: runtime account disabled and archived; purge deferred"
fi
