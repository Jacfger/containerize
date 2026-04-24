#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
provision_script="$repo_root/scripts/platform/provision-workspace.sh"

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

mockbin="$tmpdir/bin"
state_dir="$tmpdir/state"
mkdir -p "$mockbin" "$state_dir"

cat > "$mockbin/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

cmd="$1"
shift || true

case "$cmd" in
  volume)
    if [[ "${1:-}" == "create" ]]; then
      exit 0
    fi
    ;;
  container)
    if [[ "${1:-}" == "inspect" && "${2:-}" == "ws_alice" ]]; then
      exit 0
    fi
    ;;
  rm)
    if [[ "${1:-}" == "-f" && "${2:-}" == "ws_alice" ]]; then
      printf 'rm ws_alice\n' >> "$MOCK_STATE_DIR/docker.log"
      exit 0
    fi
    ;;
esac

echo "mock docker: unexpected command: $cmd $*" >&2
exit 1
EOF

auth_keys="$tmpdir/authorized_keys"
printf 'ssh-ed25519 AAAAWORKSPACEKEY alice-workspace\n' > "$auth_keys"

chmod +x "$mockbin/docker"

echo "test: reprovision keeps existing container when runtime key preflight fails"
set +e
PATH="$mockbin:$PATH" \
MOCK_STATE_DIR="$state_dir" \
bash "$provision_script" up alice --authorized-keys "$auth_keys"
exit_code=$?
set -e

if [[ $exit_code -eq 0 ]]; then
  echo "error: reprovision unexpectedly succeeded" >&2
  exit 1
fi

if [[ -f "$state_dir/docker.log" ]]; then
  echo "error: reprovision removed existing workspace before runtime key preflight passed" >&2
  exit 1
fi

echo "ok: reprovision preflight protects existing workspace container"
