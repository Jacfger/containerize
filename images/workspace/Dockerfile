FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    git \
    openssh-server \
    sudo \
    docker.io \
    && (apt-get install -y --no-install-recommends docker-compose-plugin || apt-get install -y --no-install-recommends docker-compose-v2 || true) \
    && rm -rf /var/lib/apt/lists/*

RUN useradd --create-home --shell /bin/bash dev \
    && install -d -m 0700 /home/dev/.ssh \
    && chown -R dev:dev /home/dev/.ssh \
    && printf 'dev ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/dev \
    && chmod 0440 /etc/sudoers.d/dev

COPY images/workspace/sshd_config /etc/ssh/sshd_config
COPY images/workspace/entrypoint.sh /usr/local/bin/workspace-entrypoint.sh
COPY scripts/platform/docker-wrapper.sh /opt/platform/docker-wrapper.sh

RUN chmod +x /usr/local/bin/workspace-entrypoint.sh /opt/platform/docker-wrapper.sh

EXPOSE 22

ENTRYPOINT ["/usr/local/bin/workspace-entrypoint.sh"]
