# Operations Monitoring Runbook

## Scope

Operational controls for per-user rootless Docker daemons, workspace storage, and policy compliance.

## Resource Limits

- Apply `infra/systemd/user/docker.service.d/limits.conf` for every runtime account.
- Suggested defaults:
  - `CPUQuota=200%`
  - `MemoryMax=8G`
  - `TasksMax=8192`
- Reload and restart per-user daemon after changes.

## Disk and Quota Policy

- Runtime home path: `/srv/dev-runtime/devd_<user>`.
- Backups path: `/srv/dev-runtime-backups`.
- Run cleanup cadence for stale images/volumes at least weekly.
- Remove backup archives older than retention window (default 14 days in backup script).

## Logging and Audit

- Enable event collector service per user:
  - `systemctl enable --now docker-events-collector@devd_alice.service`
- Event logs are written to:
  - `~devd_<user>/.local/share/dev-runtime/docker-events.log`
- Enable policy enforcer timer per user:
  - `systemctl enable --now policy-enforcer@devd_alice.timer`

## Backup Operations

- Run all-user backup:
  - `bash scripts/platform/backup-homes.sh`
- Run per-user backup:
  - `bash scripts/platform/backup-homes.sh --runtime-user devd_alice`
- Restore is performed manually by extracting archive into a staging path and copying required files.

## Alerting Baseline

- Alert on repeated policy violations for a user.
- Alert when daemon restarts exceed threshold.
- Alert when backup job fails or expected backup missing.
- Alert when disk usage under runtime root exceeds 80%.

## Recovery Playbook (Minimal)

1. Disable routing for impacted user in sshpiper.
2. Stop workspace container and runtime daemon.
3. Capture daemon events and relevant logs.
4. Restore from latest known-good backup if needed.
5. Re-enable routing after validation checks pass.
