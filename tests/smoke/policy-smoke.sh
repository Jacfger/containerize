#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
wrapper="$repo_root/scripts/platform/docker-wrapper.sh"
audit="$repo_root/scripts/platform/audit-policy-violations.sh"

if [[ ! -x "$wrapper" ]]; then
  echo "error: missing executable wrapper at $wrapper" >&2
  exit 1
fi

if [[ ! -x "$audit" ]]; then
  echo "error: missing executable audit script at $audit" >&2
  exit 1
fi

echo "test: wrapper allows safe command (validation mode)"
DOCKER_WRAPPER_VALIDATE_ONLY=1 REAL_DOCKER_BIN=/usr/bin/false "$wrapper" run --rm alpine:3.20 true

echo "test: wrapper blocks host network"
if DOCKER_WRAPPER_VALIDATE_ONLY=1 REAL_DOCKER_BIN=/usr/bin/false "$wrapper" run --network=host alpine:3.20 true; then
  echo "error: wrapper did not block --network=host" >&2
  exit 1
fi

echo "test: wrapper blocks sensitive root bind"
if DOCKER_WRAPPER_VALIDATE_ONLY=1 REAL_DOCKER_BIN=/usr/bin/false "$wrapper" run -v /:/host alpine:3.20 true; then
  echo "error: wrapper did not block root bind mount" >&2
  exit 1
fi

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

cat > "$tmpdir/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

cmd="$1"
shift || true

case "$cmd" in
  ps)
    if [[ "${1:-}" == "-q" ]]; then
      echo "c1"
      exit 0
    fi
    ;;
  inspect)
    echo "true|host|bridge|/:/host:bind;"
    exit 0
    ;;
  stop)
    echo "${1:-unknown}" >> "${MOCK_STOP_LOG}"
    exit 0
    ;;
esac

echo "mock docker: unexpected command" >&2
exit 1
EOF

chmod +x "$tmpdir/docker"

echo "test: audit script remediates violating container"
set +e
PATH="$tmpdir:$PATH" MOCK_STOP_LOG="$tmpdir/stopped.log" "$audit"
audit_exit=$?
set -e

if [[ $audit_exit -eq 0 ]]; then
  echo "error: audit script should have reported violations" >&2
  exit 1
fi

if [[ ! -f "$tmpdir/stopped.log" ]] || ! grep -q '^c1$' "$tmpdir/stopped.log"; then
  echo "error: audit script did not remediate violating container" >&2
  exit 1
fi

echo "ok: policy smoke checks passed"
