#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
provision_script="$repo_root/scripts/platform/provision-workspace.sh"

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

mockbin="$tmpdir/bin"
state_dir="$tmpdir/state"
container_root="$tmpdir/container-root"
runtime_home="$tmpdir/runtime-home"
mkdir -p "$mockbin" "$state_dir" "$container_root/home/dev/.ssh" "$runtime_home/.ssh"

cat > "$mockbin/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

cmd="$1"
shift || true

container_path() {
  local path="$1"
  printf '%s%s\n' "$MOCK_CONTAINER_ROOT" "$path"
}

case "$cmd" in
  volume)
    if [[ "${1:-}" == "create" ]]; then
      exit 0
    fi
    ;;
  container)
    if [[ "${1:-}" == "inspect" ]]; then
      if [[ -f "$MOCK_STATE_DIR/container-exists" ]]; then
        exit 0
      fi
      exit 1
    fi
    ;;
  run)
    printf 'run\n' >> "$MOCK_STATE_DIR/docker.log"
    : > "$MOCK_STATE_DIR/container-exists"
    exit 0
    ;;
  rm)
    if [[ "${1:-}" == "-f" && "${2:-}" == "ws_alice" ]]; then
      printf 'rm ws_alice\n' >> "$MOCK_STATE_DIR/docker.log"
      rm -f "$MOCK_STATE_DIR/container-exists"
      exit 0
    fi
    ;;
  exec)
    if [[ "${1:-}" == "--user" && "${2:-}" == "dev" && "${3:-}" == "ws_alice" ]]; then
      shift 3
      if [[ "${1:-}" == "bash" && "${2:-}" == "-lc" ]]; then
        key_file="$(container_path /home/dev/.ssh/id_runtime_docker)"
        mkdir -p "$(dirname "$key_file")"
        if [[ ! -f "$key_file" ]]; then
          printf 'PRIVATEKEY\n' > "$key_file"
        fi
        exit 0
      fi
      if [[ "${1:-}" == "ssh-keygen" && "${2:-}" == "-y" && "${3:-}" == "-f" && "${4:-}" == "/home/dev/.ssh/id_runtime_docker" ]]; then
        printf 'ssh-ed25519 AAAATESTKEY runtime-docker-alice\n'
        exit 0
      fi
    fi
    ;;
esac

echo "mock docker: unexpected command: $cmd $*" >&2
exit 1
EOF

cat > "$mockbin/sudo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
exec "$@"
EOF

cat > "$mockbin/id" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "devd_alice" ]]; then
  exit 0
fi

exec /usr/bin/id "$@"
EOF

cat > "$mockbin/getent" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" == "passwd" && "${2:-}" == "devd_alice" ]]; then
  printf 'devd_alice:x:2001:2001::%s:/usr/sbin/nologin\n' "$MOCK_RUNTIME_HOME"
  exit 0
fi

exec /usr/bin/getent "$@"
EOF

cat > "$tmpdir/fail-install.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "installer failure" >&2
exit 1
EOF

chmod +x "$mockbin/docker" "$mockbin/sudo" "$mockbin/id" "$mockbin/getent" "$tmpdir/fail-install.sh"

auth_keys="$tmpdir/authorized_keys"
printf 'ssh-ed25519 AAAAWORKSPACEKEY alice-workspace\n' > "$auth_keys"

echo "test: provision cleans up container when runtime key install fails"
set +e
PATH="$mockbin:$PATH" \
MOCK_CONTAINER_ROOT="$container_root" \
MOCK_STATE_DIR="$state_dir" \
MOCK_RUNTIME_HOME="$runtime_home" \
INSTALL_RESTRICTED_DOCKER_KEY_SCRIPT="$tmpdir/fail-install.sh" \
bash "$provision_script" up alice --authorized-keys "$auth_keys"
exit_code=$?
set -e

if [[ $exit_code -eq 0 ]]; then
  echo "error: provision unexpectedly succeeded" >&2
  exit 1
fi

if ! grep -qx 'rm ws_alice' "$state_dir/docker.log"; then
  echo "error: provision did not remove failed workspace container" >&2
  exit 1
fi

echo "ok: failed provisioning cleans up workspace container"
