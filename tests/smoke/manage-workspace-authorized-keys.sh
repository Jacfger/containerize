#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
key_script="$repo_root/scripts/platform/manage-workspace-authorized-keys.sh"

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
  container)
    if [[ "${1:-}" == "inspect" && "${2:-}" == "ws_alice" ]]; then
      exit 0
    fi
    ;;
  exec)
    if [[ "${1:-}" == "-i" && "${2:-}" == "ws_alice" ]]; then
      action="${7:-}"
      cat > "$MOCK_STATE_DIR/${action}.stdin"
      printf '%s\n' "$*" >> "$MOCK_STATE_DIR/docker.log"
      exit 0
    fi
    ;;
esac

echo "mock docker: unexpected command: $cmd $*" >&2
exit 1
EOF

chmod +x "$mockbin/docker"

append_key='ssh-ed25519 AAAAAPPEND alice-append'
replace_key='ssh-ed25519 AAAAREPLACE alice-replace'
replace_key_file="$tmpdir/alice.pub"
printf '%s\n' "$replace_key" > "$replace_key_file"

echo "test: append workspace authorized key from inline value"
PATH="$mockbin:$PATH" MOCK_STATE_DIR="$state_dir" bash "$key_script" append alice --public-key "$append_key"

if ! grep -q '^-i ws_alice /bin/sh -c' "$state_dir/docker.log"; then
  echo "error: append did not docker exec into ws_alice" >&2
  exit 1
fi

if ! grep -qx "$append_key" "$state_dir/append.stdin"; then
  echo "error: append did not pass the expected key payload" >&2
  exit 1
fi

echo "test: replace workspace authorized key from file"
PATH="$mockbin:$PATH" MOCK_STATE_DIR="$state_dir" bash "$key_script" replace alice --public-key-file "$replace_key_file"

if ! grep -qx "$replace_key" "$state_dir/replace.stdin"; then
  echo "error: replace did not pass the expected key payload" >&2
  exit 1
fi

echo "ok: workspace authorized key helper smoke checks passed"
