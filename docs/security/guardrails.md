# Guardrails and Enforcement

## Non-Negotiable Rules

- Workspaces must not mount host `/var/run/docker.sock`.
- Runtime accounts (`devd_*`) must not provide interactive shell access.
- User workloads must not run on a shared rootful Docker daemon.
- Workspace containers must not run with `--privileged`.
- Host root filesystem binds are forbidden.

## Forbidden Runtime Patterns

The wrapper and policy enforcer block or remediate the following patterns:

- `--privileged`
- `--pid=host`
- `--network=host`
- Bind mounts that expose host root or sensitive paths:
  - `/:...`
  - `/root:...`
  - `/etc:...`
  - `/boot:...`
  - `/var/lib:...`
  - `/var/run/docker.sock:...`

## SSH and Daemon Access Controls

- Runtime account keys must include a forced command:
  - `command="/usr/bin/docker system dial-stdio"`
- Runtime SSH access disables:
  - PTY allocation
  - TCP forwarding
  - agent forwarding
  - X11 forwarding
  - user rc files
- SSH daemon policy uses `Match User devd_*` to enforce these restrictions.

## VS Code and Port Safety Policy

- Default workflow is VS Code Remote SSH into workspace, then Dev Containers using the active Docker context.
- Avoid fixed host `ports:` mappings in devcontainer and compose files.
- Prefer VS Code forwarded ports and localhost-only publish patterns for exceptional cases.
- Two users must be able to run common services (for example Redis) without host port collisions.

## Enforcement Strategy

1. `scripts/platform/docker-wrapper.sh` acts as the user-facing `docker` command guardrail.
2. `scripts/platform/audit-policy-violations.sh` scans live containers and stops violating containers.
3. `policy-enforcer@.timer` runs periodic remediation on host runtime daemons.
4. `tests/smoke/policy-smoke.sh` validates that prohibited patterns are blocked.

## Exceptions

Exceptions require explicit platform admin approval and must include:

- reason for the exception
- start/end date
- affected runtime account
- compensating controls

No exceptions may grant access to shared rootful daemon or host root filesystem.
