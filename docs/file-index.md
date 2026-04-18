# Scripts and Documentation Index

This repository currently has no `README*` files, so this index covers shell scripts and existing markdown documentation.

## Shell scripts

| File | Purpose |
| --- | --- |
| `scripts/platform/create-runtime-user.sh` | Creates or reconciles a host runtime account (`devd_<user>`) with locked-down defaults and SSH key path setup. |
| `scripts/platform/remove-runtime-user.sh` | Disables runtime account access, archives runtime home data, and optionally purges the account immediately. |
| `scripts/platform/setup-rootless-docker.sh` | Installs/enables a per-user rootless Docker daemon for a runtime account and verifies rootless mode. |
| `scripts/platform/install-restricted-docker-key.sh` | Installs a forced-command SSH key for runtime accounts so access is limited to Docker API tunneling. |
| `scripts/platform/provision-workspace.sh` | Creates, starts, stops, inspects, and removes per-user workspace containers with persistent home volumes. |
| `scripts/platform/bootstrap-workspace-context.sh` | Sets up SSH config and Docker context in a workspace so Docker CLI targets the user’s rootless host daemon. |
| `scripts/platform/docker-wrapper.sh` | Policy guard wrapper for `docker` that blocks forbidden flags/mounts before executing real Docker. |
| `scripts/platform/audit-policy-violations.sh` | Scans running containers for policy violations and reports or remediates by stopping violators. |
| `scripts/platform/collect-docker-events.sh` | Streams Docker daemon events into a newline-delimited JSON log file for auditing/operations. |
| `scripts/platform/backup-homes.sh` | Creates timestamped backups of runtime home directories and prunes old archives by retention days. |
| `images/workspace/entrypoint.sh` | Workspace container startup script: initializes SSH key files, ensures wrapper path, starts `sshd`. |
| `tests/smoke/policy-smoke.sh` | Smoke test for wrapper and policy audit enforcement behavior. |
| `tests/smoke/platform-smoke.sh` | End-to-end platform smoke test for SSH access, Docker flow, persistence, and runtime account restrictions. |

## Markdown documentation

| File | Purpose |
| --- | --- |
| `docs/architecture/security-model.md` | Trust model, security boundaries, hard restrictions, threats, and residual risks for the platform. |
| `docs/security/guardrails.md` | Non-negotiable runtime rules and the enforcement/remediation strategy. |
| `docs/runbooks/user-lifecycle.md` | Onboarding, updating, offboarding, and pilot rollout workflow for users. |
| `docs/runbooks/vscode-devcontainer-usage.md` | Recommended VS Code Remote SSH + Dev Containers workflow and port-collision policy. |
| `docs/runbooks/ops-monitoring.md` | Operational guidance for limits, backups, event logging, alerting, and recovery. |
| `docs/runbooks/gpu-enablement.md` | GPU enablement policy and host-side requirements/troubleshooting guidance. |
| `docs/runbooks/pilot-checklist.md` | Checklist for pilot rollout readiness, acceptance checks, and signoffs. |
| `docs/superpowers/plans/2026-03-24-isolated-dev-workspace-platform.md` | Detailed implementation plan and file map for the isolated dev workspace platform rollout. |
