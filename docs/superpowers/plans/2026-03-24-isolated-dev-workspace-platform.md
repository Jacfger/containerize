# Isolated Dev Workspace Platform Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Provide internal users with near-native Docker dev performance and `sudo` freedom inside their workspace, while preventing direct access to host root filesystems.

**Architecture:** Users SSH through `sshpiper` into per-user workspace containers. Workspace containers have local `sudo`, persistent home volumes, and Docker CLI only. Docker commands are executed on per-user rootless host daemons via restricted SSH forced-command access (`docker system dial-stdio`), enabling Docker-outside-of-Docker without mounting host `docker.sock`.

**Tech Stack:** Ubuntu host, OpenSSH, sshpiper, Docker Engine (rootless per user), Docker Compose, VS Code Remote SSH + Dev Containers, systemd user services.

---

## Requirements and Feasibility

- Feasible: `sudo` inside workspace container without host root access.
- Feasible: Docker-outside-of-Docker without `docker.sock` mount, using Docker context over SSH.
- Feasible: data persistence across `stop/start` via named volumes or bind mounts.
- Feasible: VS Code Dev Containers workflow with forwarded ports, avoiding common host-port conflicts.
- Not feasible inside container: host kernel drivers (example: NVIDIA kernel module). Must be installed on host by admin; containers consume via runtime/toolkit pass-through.
- Security caveat: access to a shared rootful Docker daemon is effectively host-root. This plan avoids that by using per-user rootless daemons.

## Target Architecture

```text
Developer Laptop
   |
   | SSH
   v
[sshpiper gateway]
   |
   +--> [workspace container: ws_<user>]
          - user: dev (passwordless sudo INSIDE container only)
          - persistent /home/dev
          - docker CLI, no /var/run/docker.sock mount
          - VS Code remote target

Inside workspace:
docker CLI -> Docker context over SSH -> host account devd_<user>
forced command: docker system dial-stdio
   |
   v
[rootless Docker daemon per user on host]
   - isolated image/volume/network state per user
   - no host-root daemon access for users
```

## File Structure Map (to be created)

- `docs/architecture/security-model.md` - trust model, threat boundaries, residual risk.
- `docs/security/guardrails.md` - forbidden patterns and enforcement strategy.
- `docs/runbooks/user-lifecycle.md` - onboarding/offboarding flow.
- `docs/runbooks/vscode-devcontainer-usage.md` - user workflow and no-port-collision guidance.
- `docs/runbooks/gpu-enablement.md` - host driver + container runtime guidance.
- `docs/runbooks/ops-monitoring.md` - quotas, logging, alerting, and backup operations.
- `docs/runbooks/pilot-checklist.md` - pilot execution and signoff criteria.
- `scripts/platform/create-runtime-user.sh` - create host runtime account `devd_<user>`.
- `scripts/platform/remove-runtime-user.sh` - controlled teardown and archive hooks.
- `scripts/platform/setup-rootless-docker.sh` - rootless daemon install + systemd user service.
- `scripts/platform/install-restricted-docker-key.sh` - forced-command key setup.
- `scripts/platform/provision-workspace.sh` - create/update per-user workspace containers.
- `scripts/platform/bootstrap-workspace-context.sh` - configure Docker context in workspace.
- `scripts/platform/docker-wrapper.sh` - user-facing Docker wrapper that blocks unsafe defaults.
- `scripts/platform/audit-policy-violations.sh` - host-side scanner/enforcer for policy violations.
- `scripts/platform/collect-docker-events.sh` - host-side event collector for per-user daemon activity.
- `scripts/platform/backup-homes.sh` - backup/snapshot persistent homes.
- `images/workspace/Dockerfile` - workspace image with SSH and container-local sudo.
- `images/workspace/sshd_config` - hardened SSH config for workspace container.
- `images/workspace/entrypoint.sh` - startup and account bootstrap for workspace image.
- `infra/workspaces/docker-compose.yml` - workspace container definitions.
- `infra/sshpiper/docker-compose.yml` - sshpiper deployment.
- `infra/sshpiper/sshpiper.yaml` - user routing rules.
- `infra/security/daemon-access-sshd.conf` - `Match User devd_*` SSH restrictions.
- `infra/systemd/user/docker.service.d/limits.conf` - per-user daemon resource controls.
- `infra/systemd/system/policy-enforcer@.service` - service unit to run policy scan/remediation.
- `infra/systemd/system/policy-enforcer@.timer` - periodic schedule for policy enforcement.
- `infra/systemd/system/docker-events-collector@.service` - per-user Docker event logging service.
- `templates/devcontainer/devcontainer.json` - baseline devcontainer template for users.
- `tests/smoke/policy-smoke.sh` - verifies policy blocks and remediation behavior.
- `tests/smoke/platform-smoke.sh` - end-to-end verification checks.

---

### Task 1: Define trust tier and security defaults

**Files:**
- Create: `docs/architecture/security-model.md`
- Create: `docs/security/guardrails.md`

- [ ] **Step 1: Document trust assumptions**
  - Trusted internal users, but no host-root exposure.
- [ ] **Step 2: Define hard boundaries**
  - No host `docker.sock` mounts, no direct host shell for runtime accounts.
- [ ] **Step 3: Define forbidden runtime patterns**
  - No rootful shared daemon access for users.
- [ ] **Step 4: Add residual risk section**
  - Supply chain and denial-of-service risks remain; mitigate via policy + quotas.
- [ ] **Step 5: Commit**
  - `git add docs/architecture/security-model.md docs/security/guardrails.md && git commit -m "docs: define trust model and guardrails"`

---

### Task 2: Provision per-user host runtime accounts

**Files:**
- Create: `scripts/platform/create-runtime-user.sh`
- Create: `scripts/platform/remove-runtime-user.sh`
- Create: `docs/runbooks/user-lifecycle.md`

- [ ] **Step 1: Implement account creation**
  - Create `devd_<user>` with dedicated home and no sudo group.
- [ ] **Step 2: Implement account removal workflow**
  - Disable login, archive data path, remove account only after retention window.
- [ ] **Step 3: Add idempotency checks**
  - Re-running create/remove should not break state.
- [ ] **Step 4: Verify**
  - Run: `bash scripts/platform/create-runtime-user.sh alice`
  - Expected: account exists, no sudo privileges.
- [ ] **Step 5: Commit**
  - `git add scripts/platform/create-runtime-user.sh scripts/platform/remove-runtime-user.sh docs/runbooks/user-lifecycle.md && git commit -m "feat: add runtime account lifecycle scripts"`

---

### Task 3: Install and run per-user rootless Docker daemons

**Files:**
- Create: `scripts/platform/setup-rootless-docker.sh`
- Create: `infra/systemd/user/docker.service.d/limits.conf`
- Modify: `docs/runbooks/user-lifecycle.md`

- [ ] **Step 1: Install rootless prerequisites**
  - `uidmap`, `slirp4netns`, `fuse-overlayfs`, Docker rootless extras.
- [ ] **Step 2: Install daemon under each runtime account**
  - Use `dockerd-rootless-setuptool.sh install`.
- [ ] **Step 3: Enable persistent user service**
  - `loginctl enable-linger devd_<user>` and start user docker service.
- [ ] **Step 4: Verify**
  - Run: `sudo -iu devd_alice docker info`
  - Expected: rootless mode reported, daemon active.
- [ ] **Step 5: Commit**
  - `git add scripts/platform/setup-rootless-docker.sh infra/systemd/user/docker.service.d/limits.conf docs/runbooks/user-lifecycle.md && git commit -m "feat: set up per-user rootless daemons"`

---

### Task 4: Restrict SSH to Docker API only (no shell)

**Files:**
- Create: `scripts/platform/install-restricted-docker-key.sh`
- Create: `infra/security/daemon-access-sshd.conf`
- Modify: `docs/security/guardrails.md`

- [ ] **Step 1: Add forced-command key rule**
  - Authorized key uses `command="/usr/bin/docker system dial-stdio"` and disables PTY/forwarding.
- [ ] **Step 2: Add sshd match policy**
  - `Match User devd_*` with no password auth and no generic forwarding.
- [ ] **Step 3: Reload SSH daemon**
  - Validate syntax, then reload.
- [ ] **Step 4: Verify**
  - `ssh devd_alice@host id` should not provide shell.
  - `docker --host ssh://devd_alice@host ps` should work.
- [ ] **Step 5: Commit**
  - `git add scripts/platform/install-restricted-docker-key.sh infra/security/daemon-access-sshd.conf docs/security/guardrails.md && git commit -m "feat: restrict daemon SSH access to docker API"`

---

### Task 5: Build workspace container image with internal sudo

**Files:**
- Create: `images/workspace/Dockerfile`
- Create: `images/workspace/sshd_config`
- Create: `images/workspace/entrypoint.sh`

- [ ] **Step 1: Create image with required tools**
  - Install `openssh-server`, `sudo`, `git`, `docker-cli`, compose plugin.
- [ ] **Step 2: Add workspace user**
  - `dev` user with `NOPASSWD:ALL` in `/etc/sudoers.d/dev`.
- [ ] **Step 3: Harden SSH in workspace**
  - Key auth only, no root login.
- [ ] **Step 4: Verify**
  - `sudo id` inside workspace returns root.
  - `/var/run/docker.sock` is absent.
- [ ] **Step 5: Commit**
  - `git add images/workspace/Dockerfile images/workspace/sshd_config images/workspace/entrypoint.sh && git commit -m "feat: add workspace image with container-local sudo"`

---

### Task 6: Deploy persistent per-user workspace containers

**Files:**
- Create: `infra/workspaces/docker-compose.yml`
- Create: `scripts/platform/provision-workspace.sh`
- Modify: `docs/runbooks/user-lifecycle.md`

- [ ] **Step 1: Define workspace service**
  - One container per user, named volume for `/home/dev`, restart policy enabled.
- [ ] **Step 2: Explicitly avoid dangerous mounts**
  - No host root bind, no `docker.sock`, no privileged mode.
- [ ] **Step 3: Implement controlled teardown**
  - Default remove container only; separate `--purge` path removes volume.
- [ ] **Step 4: Verify persistence**
  - Create file in `/home/dev`, stop/start container, confirm file remains.
- [ ] **Step 5: Commit**
  - `git add infra/workspaces/docker-compose.yml scripts/platform/provision-workspace.sh docs/runbooks/user-lifecycle.md && git commit -m "feat: add persistent workspace lifecycle"`

---

### Task 7: Configure sshpiper gateway routing

**Files:**
- Create: `infra/sshpiper/docker-compose.yml`
- Create: `infra/sshpiper/sshpiper.yaml`
- Modify: `docs/runbooks/user-lifecycle.md`

- [ ] **Step 1: Deploy sshpiper service**
  - Gateway listens on SSH entrypoint.
- [ ] **Step 2: Configure per-user backend routing**
  - Route `user -> ws_<user>:22`.
- [ ] **Step 3: Add health checks**
  - Ensure gateway and target workspace availability.
- [ ] **Step 4: Verify**
  - `ssh <user>@gateway` lands in workspace shell.
- [ ] **Step 5: Commit**
  - `git add infra/sshpiper/docker-compose.yml infra/sshpiper/sshpiper.yaml docs/runbooks/user-lifecycle.md && git commit -m "feat: route user SSH through sshpiper"`

---

### Task 8: Bootstrap Docker context in workspace (Docker-outside-of-Docker)

**Files:**
- Create: `scripts/platform/bootstrap-workspace-context.sh`
- Create: `docs/runbooks/vscode-devcontainer-usage.md`

- [ ] **Step 1: Install restricted SSH key in workspace user home**
  - Key only for daemon API tunnel.
- [ ] **Step 2: Create Docker context**
  - `docker context create host-rootless --docker "host=ssh://devd_<user>@<host>"`
- [ ] **Step 3: Set default context**
  - `docker context use host-rootless`.
- [ ] **Step 4: Verify**
  - `docker run --rm hello-world` succeeds and runs on host rootless daemon.
- [ ] **Step 5: Commit**
  - `git add scripts/platform/bootstrap-workspace-context.sh docs/runbooks/vscode-devcontainer-usage.md && git commit -m "feat: wire workspace docker CLI to host rootless daemon"`

---

### Task 9: Enable VS Code Dev Containers workflow without port collisions

**Files:**
- Modify: `docs/runbooks/vscode-devcontainer-usage.md`
- Create: `templates/devcontainer/devcontainer.json`
- Modify: `docs/security/guardrails.md`

- [ ] **Step 1: Document workflow**
  - Remote SSH into workspace, Dev Containers uses active Docker context.
- [ ] **Step 2: Define port policy**
  - Prefer no fixed `ports:`; use VS Code forwarded ports.
- [ ] **Step 3: Provide template**
  - Include `forwardPorts` examples and localhost-only publish patterns when needed.
- [ ] **Step 4: Verify**
  - Two users run Redis simultaneously without fixed host port conflicts.
- [ ] **Step 5: Commit**
  - `git add docs/runbooks/vscode-devcontainer-usage.md templates/devcontainer/devcontainer.json docs/security/guardrails.md && git commit -m "docs: add vscode and port-forwarding workflow"`

---

### Task 10: Apply runtime guardrails and policy checks

**Files:**
- Create: `scripts/platform/docker-wrapper.sh`
- Create: `scripts/platform/audit-policy-violations.sh`
- Create: `infra/systemd/system/policy-enforcer@.service`
- Create: `infra/systemd/system/policy-enforcer@.timer`
- Modify: `images/workspace/entrypoint.sh`
- Modify: `docs/security/guardrails.md`
- Create: `tests/smoke/policy-smoke.sh`

- [ ] **Step 1: Implement safe wrapper checks**
  - Reject `--pid=host`, `--network=host`, root bind mounts, and high-risk patterns.
- [ ] **Step 2: Make wrapper default in workspace profile**
  - Install wrapper default via `images/workspace/entrypoint.sh` so every shell session uses guarded Docker command path.
- [ ] **Step 3: Add host-side policy enforcer**
  - Implement `scripts/platform/audit-policy-violations.sh` and systemd timer/service to detect and stop violating containers.
- [ ] **Step 4: Verify**
  - Wrapper blocks unsafe test command and enforcer remediates intentionally injected violation.
- [ ] **Step 5: Commit**
  - `git add scripts/platform/docker-wrapper.sh scripts/platform/audit-policy-violations.sh infra/systemd/system/policy-enforcer@.service infra/systemd/system/policy-enforcer@.timer images/workspace/entrypoint.sh docs/security/guardrails.md tests/smoke/policy-smoke.sh && git commit -m "feat: add guardrail wrapper and host policy enforcer"`

---

### Task 11: Add quotas, audit logging, and backup operations

**Files:**
- Modify: `infra/systemd/user/docker.service.d/limits.conf`
- Create: `scripts/platform/backup-homes.sh`
- Create: `scripts/platform/collect-docker-events.sh`
- Create: `infra/systemd/system/docker-events-collector@.service`
- Create: `docs/runbooks/ops-monitoring.md`
- Create: `docs/runbooks/gpu-enablement.md`

- [ ] **Step 1: Configure per-user resource limits**
  - CPU, memory, process caps for each user daemon.
- [ ] **Step 2: Add disk management policy**
  - Quotas for home/workspace storage and image cache cleanup cadence.
- [ ] **Step 3: Add audit/log collection**
  - Implement `scripts/platform/collect-docker-events.sh` and `infra/systemd/system/docker-events-collector@.service` to capture per-user Docker daemon events.
- [ ] **Step 4: Add backup and GPU runbooks**
  - Snapshot named volumes or bind mount homes, and document host driver/toolkit requirements for GPU projects.
- [ ] **Step 5: Commit**
  - `git add infra/systemd/user/docker.service.d/limits.conf scripts/platform/backup-homes.sh scripts/platform/collect-docker-events.sh infra/systemd/system/docker-events-collector@.service docs/runbooks/ops-monitoring.md docs/runbooks/gpu-enablement.md && git commit -m "ops: add quotas logging backup and GPU runbooks"`

---

### Task 12: Pilot rollout, acceptance testing, and go-live decision

**Files:**
- Create: `tests/smoke/platform-smoke.sh`
- Create: `docs/runbooks/pilot-checklist.md`
- Modify: `docs/runbooks/user-lifecycle.md`

- [ ] **Step 1: Onboard 1-2 pilot users**
  - Configure accounts, workspaces, and contexts end-to-end.
- [ ] **Step 2: Run smoke suite**
  - Validate login, sudo-in-container, Docker-outside-of-Docker, persistence, and VS Code flow.
- [ ] **Step 3: Validate security boundaries**
  - Confirm no host shell via daemon accounts and no host root mount path.
- [ ] **Step 4: Capture feedback and tune defaults**
  - Port workflow, devcontainer ergonomics, and docs clarity.
- [ ] **Step 5: Commit**
  - `git add tests/smoke/platform-smoke.sh docs/runbooks/pilot-checklist.md docs/runbooks/user-lifecycle.md && git commit -m "chore: add pilot checklist and end-to-end smoke validation"`

---

## Acceptance Criteria (Platform-Level)

- Users can run `sudo` inside workspace container but cannot access host root filesystem.
- Docker commands from workspace create containers on host rootless daemon (outside workspace container).
- VS Code Dev Containers works with forwarded ports and without fixed host port collisions.
- `stop/start` preserves user home data.
- Cleanup only removes data when explicit purge path is invoked.
- No direct user access to shared rootful daemon or host shell through daemon accounts.
- GPU-enabled projects run only after host-side driver/toolkit provisioning.

## GPU and Special Driver Policy

- Kernel drivers must be installed on host by platform admins.
- For NVIDIA:
  - install host driver + NVIDIA container toolkit on host.
  - expose GPUs to eligible user daemons/containers via supported runtime path.
- If a team needs custom kernel modules frequently, route that workload to dedicated VMs (not shared Docker host).

## Conclusion: How the 12 implementation points are achieved

1. **Trust tier and defaults** are achieved by Task 1 security model and guardrails docs.
2. **Per-user host service accounts** are achieved by Task 2 account lifecycle scripts.
3. **Per-user rootless daemon setup** is achieved by Task 3 rootless install + lingered user services.
4. **Restricted daemon access** is achieved by Task 4 forced-command SSH keys and `Match User` restrictions.
5. **Container-local sudo only** is achieved by Task 5 workspace image design and sudoers config.
6. **Persistent workspace storage** is achieved by Task 6 named volumes + explicit purge workflow.
7. **Transparent SSH experience** is achieved by Task 7 sshpiper user-to-workspace routing.
8. **Docker-outside-of-Docker without socket mount** is achieved by Task 8 Docker context over restricted SSH.
9. **VS Code devcontainer compatibility and no port conflicts** are achieved by Task 9 workflow + port policy.
10. **Runtime security guardrails** are achieved by Task 10 wrapper checks, host-side policy enforcement timer, and policy smoke tests.
11. **Resource safety and operational durability** are achieved by Task 11 quotas, logs, and backups.
12. **Real-world validation before broad rollout** is achieved by Task 12 pilot + end-to-end acceptance checks.

With these 12 tasks completed, the platform meets the original goal: users get high-velocity dev privileges (`sudo`, package installs, local Docker testing) while host root filesystem exposure is materially reduced.
