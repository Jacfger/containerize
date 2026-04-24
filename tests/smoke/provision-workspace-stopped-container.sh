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
    if [[ "${1:-}" == "inspect" && "${2:-}" == "ws_alice" ]]; then
      exit 0
    fi
    ;;
  inspect)
    if [[ "${1:-}" == "--format" && "${3:-}" == "ws_alice" ]]; then
      printf 'false\n'
      exit 0
    fi
    ;;
  rm)
    if [[ "${1:-}" == "-f" && "${2:-}" == "ws_alice" ]]; then
      printf 'rm ws_alice\n' >> "$MOCK_STATE_DIR/docker.log"
      exit 0
    fi
    ;;
  run)
    printf 'run %s\n' "$*" >> "$MOCK_STATE_DIR/docker.log"
    : > "$MOCK_STATE_DIR/new-container-started"
    exit 0
    ;;
  exec)
    if [[ "${1:-}" == "--user" && "${2:-}" == "dev" && "${3:-}" == "ws_alice" ]]; then
      if [[ ! -f "$MOCK_STATE_DIR/new-container-started" ]]; then
        echo "container not running" >&2
        exit 1
      fi
      shift 3
      if [[ "${1:-}" == "bash" && "${2:-}" == "-lc" ]]; then
        key_file="$(container_path /home/dev/.ssh/id_runtime_docker)"
        mkdir -p "$(dirname "$key_file")"
        printf 'PRIVATEKEY\n' > "$key_file"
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

cat > "$tmpdir/install-restricted-docker-key.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'command="/usr/bin/docker system dial-stdio",no-agent-forwarding,no-port-forwarding,no-pty,no-user-rc,no-X11-forwarding %s\n' "$(<"$2")" > "$MOCK_RUNTIME_HOME/.ssh/authorized_keys"
EOF

chmod +x "$mockbin/docker" "$mockbin/sudo" "$mockbin/id" "$mockbin/getent" "$tmpdir/install-restricted-docker-key.sh"

echo "test: reprovision recreates a stopped container without requiring docker exec on the old one"
PATH="$mockbin:$PATH" \
MOCK_CONTAINER_ROOT="$container_root" \
MOCK_STATE_DIR="$state_dir" \
MOCK_RUNTIME_HOME="$runtime_home" \
INSTALL_RESTRICTED_DOCKER_KEY_SCRIPT="$tmpdir/install-restricted-docker-key.sh" \
bash "$provision_script" up alice

if ! grep -qx 'rm ws_alice' "$state_dir/docker.log"; then
  echo "error: reprovision did not replace the stopped workspace container" >&2
  exit 1
fi

if ! grep -q '^run ' "$state_dir/docker.log"; then
  echo "error: reprovision did not start the replacement workspace container" >&2
  exit 1
fi

if grep -q 'AUTHORIZED_KEYS_FILE=/run/secrets/authorized_keys' "$state_dir/docker.log"; then
  echo "error: reprovision still injects AUTHORIZED_KEYS_FILE into docker run" >&2
  exit 1
fi

if grep -q '/run/secrets/authorized_keys:ro' "$state_dir/docker.log"; then
  echo "error: reprovision still bind-mounts authorized_keys into docker run" >&2
  exit 1
fi

if [[ ! -f "$runtime_home/.ssh/authorized_keys" ]]; then
  echo "error: reprovision did not ensure runtime key access for the replacement container" >&2
  exit 1
fi

echo "ok: reprovision recovers from a stopped workspace container"
