#!/usr/bin/env bash
set -euo pipefail

install -d -m 0755 /run/sshd
install -d -m 0700 -o dev -g dev /home/dev/.ssh

if [[ -n "${AUTHORIZED_KEYS:-}" ]]; then
  printf '%s\n' "$AUTHORIZED_KEYS" > /home/dev/.ssh/authorized_keys
fi

if [[ -n "${AUTHORIZED_KEYS_FILE:-}" && -f "${AUTHORIZED_KEYS_FILE}" ]]; then
  cp "${AUTHORIZED_KEYS_FILE}" /home/dev/.ssh/authorized_keys
fi

if [[ -f /home/dev/.ssh/authorized_keys ]]; then
  chown dev:dev /home/dev/.ssh/authorized_keys
  chmod 0600 /home/dev/.ssh/authorized_keys
fi

if [[ -S /var/run/docker.sock ]]; then
  rm -f /var/run/docker.sock
fi

if [[ -x /opt/platform/docker-wrapper.sh ]]; then
  install -m 0755 /opt/platform/docker-wrapper.sh /usr/local/bin/docker
fi

cat > /etc/profile.d/10-docker-wrapper-path.sh <<'EOF'
export PATH=/usr/local/bin:$PATH
EOF

exec /usr/sbin/sshd -D -e
