# Platform Scripts README

This directory contains the platform/admin scripts used to provision, secure, monitor, and retire per-user development workspaces.

At a high level, the platform is split into two layers:

- **Workspace container (`ws_<user>`)**: the developer-facing shell, SSH target, and persistent `/home/dev` environment.
- **Runtime account (`devd_<user>`)**: a host Linux account that owns a **per-user rootless Docker daemon**.

Docker commands run inside the workspace are intended to flow to the runtime account's rootless daemon over SSH using a restricted forced command, rather than through a shared rootful daemon or a mounted `/var/run/docker.sock`.

---

## Table of Contents

- [Architecture Summary](#architecture-summary)
- [Script and Document Map](#script-and-document-map)
  - [Scripts in this directory](#scripts-in-this-directory)
  - [Related documents](#related-documents)
- [Admin Workflows](#admin-workflows)
  - [Onboard a new user](#onboard-a-new-user)
  - [Validate a user setup](#validate-a-user-setup)
  - [Maintain or update an existing user](#maintain-or-update-an-existing-user)
  - [Back up runtime homes](#back-up-runtime-homes)
  - [Audit policy compliance](#audit-policy-compliance)
  - [Offboard a user](#offboard-a-user)
- [Who Uses What](#who-uses-what)
- [Operational Notes and Caveats](#operational-notes-and-caveats)

---

## Architecture Summary

This folder supports a platform design where:

1. An admin creates a host runtime account named `devd_<user>`.
2. That account gets its own **rootless Docker daemon**.
3. A user-facing workspace container `ws_<user>` is provisioned with persistent `/home/dev` storage.
4. Docker CLI inside the workspace connects over SSH to the runtime account using a restricted key that only permits `docker system dial-stdio`.
5. A wrapper and host-side audit script block or remediate dangerous Docker patterns such as `--privileged`, `--network=host`, `--pid=host`, and sensitive host bind mounts.

This gives developers a Docker-based workflow without exposing a shared rootful host daemon or mounting the host Docker socket into the workspace container.

---

## Script and Document Map

### Scripts in this directory

#### `create-runtime-user.sh`

Creates or reconciles the host runtime account `devd_<workspace-user>`. It ensures the account exists with the expected home directory under `/srv/dev-runtime`, locks the password, removes sudo membership, and prepares `~/.ssh/authorized_keys` for restricted runtime access.

#### `setup-rootless-docker.sh`

Installs and enables a **per-user rootless Docker daemon** for `devd_<workspace-user>`. It installs rootless prerequisites, runs `dockerd-rootless-setuptool.sh`, enables the user-level Docker service, and verifies that `docker info` reports rootless mode.

#### `install-restricted-docker-key.sh`

Installs a public key for the runtime account with a forced command of `docker system dial-stdio`. This allows Docker API access over SSH while preventing normal shell usage, PTY allocation, and forwarding features.

#### `ensure-runtime-docker-key.sh`

Ensures the workspace container has a persistent `id_runtime_docker` keypair under `/home/dev/.ssh` and installs the derived public key onto the matching runtime account. `provision-workspace.sh up` runs this automatically so admins do not need to hand-generate a runtime key.

#### `provision-workspace.sh`

Creates, starts, stops, inspects, or removes a per-user workspace container named `ws_<user>`. The workspace persists `/home/dev` via a Docker named volume, while SSH login keys are managed separately so admins can add or rotate access without bind-mounting a host file.

#### `manage-workspace-authorized-keys.sh`

Appends or replaces SSH public keys in `/home/dev/.ssh/authorized_keys` for a running workspace container. This is the admin path for granting or rotating workspace SSH access after provisioning.

#### `bootstrap-workspace-context.sh`

Configures a Docker CLI context that targets the runtime account over SSH. This is the bridge that makes `docker` inside the workspace talk to the correct per-user rootless daemon on the host.

#### `docker-wrapper.sh`

Acts as the user-facing `docker` command guardrail. It blocks dangerous flags and mount patterns like `--privileged`, `--network=host`, `--pid=host`, and binds of sensitive host paths such as `/`, `/etc`, `/var/lib`, and `/var/run/docker.sock`.

#### `audit-policy-violations.sh`

Scans live running containers for forbidden runtime patterns and either reports them or stops them. This is the host-side remediation layer that backs up the wrapper.

#### `collect-docker-events.sh`

Streams Docker daemon events into a newline-delimited JSON log file. This is an observability/ops helper for recording daemon activity over time.

#### `backup-homes.sh`

Creates timestamped tarball backups of runtime home directories under `/srv/dev-runtime`. It can back up one runtime user or all `devd_*` homes and applies retention-based cleanup to old archives.

#### `remove-runtime-user.sh`

Disables a runtime account, archives its home directory, and optionally purges the account and home immediately. This is the controlled offboarding path for `devd_<workspace-user>`.

### Related documents

#### `docs/runbooks/user-lifecycle.md`

Primary runbook for onboarding, validation, updating, and offboarding users. If you are performing real platform operations, this is the first supporting document to read alongside this README.

#### `docs/security/guardrails.md`

Defines the non-negotiable runtime restrictions: no shared rootful daemon, no host `docker.sock` mount, no privileged workspaces, and no sensitive host filesystem binds. It also explains the enforcement model.

#### `docs/runbooks/ops-monitoring.md`

Operations-focused notes covering monitoring, backups, and operational controls around the per-user runtime daemons.

#### `docs/runbooks/vscode-devcontainer-usage.md`

Explains the intended developer workflow for using VS Code Remote SSH and Dev Containers with the active Docker context.

#### `docs/superpowers/plans/2026-03-24-isolated-dev-workspace-platform.md`

Historical implementation plan that explains the architectural intent of the whole platform. Useful when you want the reasoning behind the current script set.

---

## Admin Workflows

### Onboard a new user

Example user: `alice`

1. Create the runtime account:

   ```bash
   bash scripts/platform/create-runtime-user.sh alice
   ```

2. Install and enable rootless Docker for that runtime account:

   ```bash
   bash scripts/platform/setup-rootless-docker.sh alice
   ```

3. Provision the workspace container:

   ```bash
   bash scripts/platform/provision-workspace.sh up alice \
      --ssh-port 2201
   bash scripts/platform/manage-workspace-authorized-keys.sh append alice \
      --public-key-file /path/to/alice-workspace.pub
   ```

    This also generates a persistent runtime Docker SSH key inside the workspace home, installs the matching public key for `devd_alice`, and then adds the developer login key to the workspace's `authorized_keys` file.

4. Bootstrap the Docker context inside the workspace environment:

   ```bash
   bash scripts/platform/bootstrap-workspace-context.sh \
     --workspace-user dev \
     --runtime-user alice \
     --host docker-host.internal
   ```

5. Confirm any gateway routing or SSH entrypoint configuration outside this folder is also updated if your deployment requires it.

### Validate a user setup

After onboarding, validate the following:

1. Rootless Docker is active for the runtime account:

   ```bash
   sudo -iu devd_alice docker info
   ```

   Expected: output indicates rootless mode.

2. Runtime SSH does not expose a normal shell:

   ```bash
   ssh devd_alice@host id
   ```

   Expected: no interactive shell access.

3. Docker API access from inside the workspace works:

   ```bash
   ssh alice@gateway 'docker run --rm hello-world >/dev/null'
   ```

4. Workspace container exists and is reachable:

   ```bash
   bash scripts/platform/provision-workspace.sh status alice
   ```

5. Persistence works: create a file in `/home/dev`, restart the workspace, and confirm the file still exists.

### Maintain or update an existing user

Common maintenance actions:

#### Reconcile runtime account state

Safe to re-run if you want to ensure the runtime account still matches expectations:

```bash
bash scripts/platform/create-runtime-user.sh alice
```

#### Re-run rootless Docker setup after host package changes

```bash
bash scripts/platform/setup-rootless-docker.sh alice
```

#### Reprovision workspace container with new image or keys

```bash
bash scripts/platform/provision-workspace.sh up alice \
  --image workspace:latest \
  --ssh-port 2201
bash scripts/platform/manage-workspace-authorized-keys.sh replace alice \
  --public-key-file /path/to/alice-workspace.pub
```

Note: `up` recreates the container if it already exists, but preserves the home volume by design.

#### Start or stop a workspace

```bash
bash scripts/platform/provision-workspace.sh start alice
bash scripts/platform/provision-workspace.sh stop alice
```

#### Check workspace status

```bash
bash scripts/platform/provision-workspace.sh status alice
```

### Back up runtime homes

Back up all runtime homes:

```bash
bash scripts/platform/backup-homes.sh
```

Back up a specific runtime user:

```bash
bash scripts/platform/backup-homes.sh --runtime-user devd_alice
```

Use alternate source/output roots or retention if needed:

```bash
bash scripts/platform/backup-homes.sh \
  --source-root /srv/dev-runtime \
  --output-root /srv/dev-runtime-backups \
  --retention-days 30
```

### Audit policy compliance

Report only:

```bash
bash scripts/platform/audit-policy-violations.sh --report-only
```

Report and remediate by stopping violators:

```bash
bash scripts/platform/audit-policy-violations.sh
```

Collect Docker daemon events:

```bash
bash scripts/platform/collect-docker-events.sh
```

Collect events into a custom log file and time window:

```bash
bash scripts/platform/collect-docker-events.sh \
  --output /var/log/dev-runtime/docker-events.log \
  --since 1h
```

### Offboard a user

Disable and archive the runtime account while preserving data for retention review:

```bash
bash scripts/platform/remove-runtime-user.sh alice --retention-days 30
```

Remove the workspace container but preserve its home volume:

```bash
bash scripts/platform/provision-workspace.sh remove alice
```

If the user should be fully purged immediately:

```bash
bash scripts/platform/provision-workspace.sh remove alice --purge
bash scripts/platform/remove-runtime-user.sh alice --purge-now
```

---

## Who Uses What

### Platform admins / operators

Admins are the main audience for these scripts. They use this folder to:

- create and retire runtime accounts
- install per-user rootless daemons
- install or rotate restricted runtime keys
- create and maintain workspace containers
- run backup, audit, and monitoring workflows

Several scripts require root and are intended to run on the host.

### Developers / workspace users

Developers generally do **not** run most of these scripts directly. Their normal workflow is:

1. SSH into their workspace container.
2. Work inside `/home/dev`.
3. Use the normal `docker` command from inside the workspace.

Inside the workspace, the `docker` command is wrapped by `docker-wrapper.sh`, but this is intended to be transparent. Users type `docker ...` normally and only notice the wrapper when a forbidden pattern is blocked.

---

## Operational Notes and Caveats

- **No host `docker.sock` mount**: this design intentionally avoids exposing `/var/run/docker.sock` in the workspace because access to a shared rootful daemon is treated as too powerful.
- **Rootless is risk reduction, not magic**: a per-user rootless daemon reduces blast radius compared to a shared rootful daemon, but it does not eliminate all security risk.
- **Workspace persistence is limited to `/home/dev`**: `provision-workspace.sh` persists `/home/dev` with a named volume. Recreating the container preserves that home volume unless `--purge` is used.
- **Wrapper is a guardrail, not the only control**: `docker-wrapper.sh` blocks bad CLI patterns, while `audit-policy-violations.sh` provides host-side detection/remediation for live containers.
- **Runtime and workspace are intentionally separate**: the workspace container is the user shell/editor environment; the runtime account owns the host-side Docker backend.
- **Some workflows depend on surrounding infrastructure**: SSH gatewaying, routing, or user entrypoint configuration may live outside this directory.

---

## Quick Reference

Create a user:

```bash
bash scripts/platform/create-runtime-user.sh alice
bash scripts/platform/setup-rootless-docker.sh alice
bash scripts/platform/provision-workspace.sh up alice --ssh-port 2201
bash scripts/platform/manage-workspace-authorized-keys.sh append alice --public-key-file /path/to/alice-workspace.pub
```

Maintain a user:

```bash
bash scripts/platform/provision-workspace.sh status alice
bash scripts/platform/provision-workspace.sh stop alice
bash scripts/platform/provision-workspace.sh start alice
bash scripts/platform/backup-homes.sh --runtime-user devd_alice
```

Offboard a user:

```bash
bash scripts/platform/remove-runtime-user.sh alice --retention-days 30
bash scripts/platform/provision-workspace.sh remove alice
```
