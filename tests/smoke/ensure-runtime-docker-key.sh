#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
helper="$repo_root/scripts/platform/ensure-runtime-docker-key.sh"

if [[ ! -x "$helper" ]]; then
  echo "error: missing executable helper at $helper" >&2
  exit 1
fi

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

mockbin="$tmpdir/bin"
container_root="$tmpdir/container-root"
state_dir="$tmpdir/state"
runtime_home="$tmpdir/runtime-home"
mkdir -p "$mockbin" "$container_root/home/dev/.ssh" "$state_dir" "$runtime_home/.ssh"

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
  container)
    if [[ "${1:-}" == "inspect" && "${2:-}" == "ws_alice" ]]; then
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
          count_file="$MOCK_STATE_DIR/generate-count"
          count=0
          if [[ -f "$count_file" ]]; then
            count="$(<"$count_file")"
          fi
          printf '%s\n' "$((count + 1))" > "$count_file"
        fi
        exit 0
      fi
      if [[ "${1:-}" == "ssh-keygen" && "${2:-}" == "-y" && "${3:-}" == "-f" && "${4:-}" == "/home/dev/.ssh/id_runtime_docker" ]]; then
        key_file="$(container_path /home/dev/.ssh/id_runtime_docker)"
        if [[ ! -f "$key_file" ]]; then
          echo "missing private key" >&2
          exit 1
        fi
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

workspace_user="$1"
pubkey_file="$2"
printf '%s|%s\n' "$workspace_user" "$(<"$pubkey_file")" >> "$MOCK_STATE_DIR/install-log"
printf 'command="/usr/bin/docker system dial-stdio",no-agent-forwarding,no-port-forwarding,no-pty,no-user-rc,no-X11-forwarding %s\n' "$(<"$pubkey_file")" > "$MOCK_RUNTIME_HOME/.ssh/authorized_keys"
EOF

chmod +x "$mockbin/docker" "$mockbin/sudo" "$mockbin/id" "$mockbin/getent" "$tmpdir/install-restricted-docker-key.sh"

echo "test: helper generates missing runtime key and installs derived public key"
PATH="$mockbin:$PATH" \
MOCK_CONTAINER_ROOT="$container_root" \
MOCK_STATE_DIR="$state_dir" \
MOCK_RUNTIME_HOME="$runtime_home" \
INSTALL_RESTRICTED_DOCKER_KEY_SCRIPT="$tmpdir/install-restricted-docker-key.sh" \
"$helper" alice

key_file="$container_root/home/dev/.ssh/id_runtime_docker"
if [[ ! -f "$key_file" ]]; then
  echo "error: helper did not create runtime private key" >&2
  exit 1
fi

if [[ ! -f "$state_dir/install-log" ]] || ! grep -qx 'alice|ssh-ed25519 AAAATESTKEY runtime-docker-alice' "$state_dir/install-log"; then
  echo "error: helper did not install derived public key" >&2
  exit 1
fi

if [[ ! -f "$state_dir/generate-count" ]] || [[ "$(<"$state_dir/generate-count")" != "1" ]]; then
  echo "error: helper did not generate key exactly once on first run" >&2
  exit 1
fi

echo "test: helper reuses existing runtime key on second run"
PATH="$mockbin:$PATH" \
MOCK_CONTAINER_ROOT="$container_root" \
MOCK_STATE_DIR="$state_dir" \
MOCK_RUNTIME_HOME="$runtime_home" \
INSTALL_RESTRICTED_DOCKER_KEY_SCRIPT="$tmpdir/install-restricted-docker-key.sh" \
"$helper" alice

if [[ "$(<"$state_dir/generate-count")" != "1" ]]; then
  echo "error: helper regenerated existing runtime key" >&2
  exit 1
fi

if [[ "$(wc -l < "$state_dir/install-log")" != "1" ]]; then
  echo "error: helper reinstalled an already-present runtime public key" >&2
  exit 1
fi

echo "test: helper repairs unrestricted runtime key entries"
rm -f "$state_dir/install-log" "$runtime_home/.ssh/authorized_keys"
printf 'ssh-ed25519 AAAATESTKEY runtime-docker-alice\n' > "$runtime_home/.ssh/authorized_keys"

PATH="$mockbin:$PATH" \
MOCK_CONTAINER_ROOT="$container_root" \
MOCK_STATE_DIR="$state_dir" \
MOCK_RUNTIME_HOME="$runtime_home" \
INSTALL_RESTRICTED_DOCKER_KEY_SCRIPT="$tmpdir/install-restricted-docker-key.sh" \
"$helper" alice

if [[ ! -f "$state_dir/install-log" ]] || [[ "$(wc -l < "$state_dir/install-log")" != "1" ]]; then
  echo "error: helper did not rewrite unrestricted runtime key entry" >&2
  exit 1
fi

if [[ "$(wc -l < "$runtime_home/.ssh/authorized_keys")" != "1" ]]; then
  echo "error: helper left duplicate runtime key entries behind" >&2
  exit 1
fi

if ! grep -qx 'command="/usr/bin/docker system dial-stdio",no-agent-forwarding,no-port-forwarding,no-pty,no-user-rc,no-X11-forwarding ssh-ed25519 AAAATESTKEY runtime-docker-alice' "$runtime_home/.ssh/authorized_keys"; then
  echo "error: helper did not leave only the restricted runtime key entry" >&2
  exit 1
fi

echo "ok: runtime docker key helper smoke checks passed"
