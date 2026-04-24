# User Lifecycle Runbook

## Purpose

Operational workflow for onboarding, updating, and offboarding developer workspaces backed by per-user rootless host Docker daemons.

## Preflight Requirements

- Host has Docker engine packages and rootless dependencies available.
- `sshpiper` service is deployed and reachable.
- Workspace image is built and available to the local registry or host daemon.
- Admin runs lifecycle scripts as root.

## Onboarding (New User)

Given workspace user `alice`:

1. Create runtime account:
   - `bash scripts/platform/create-runtime-user.sh alice`
2. Install per-user rootless daemon:
   - `bash scripts/platform/setup-rootless-docker.sh alice`
3. Provision workspace container:
   - `bash scripts/platform/provision-workspace.sh up alice --ssh-port 2201`
   - `bash scripts/platform/manage-workspace-authorized-keys.sh append alice --public-key-file /path/to/alice-workspace.pub`
   - This also generates the persistent runtime Docker SSH key inside `/home/dev/.ssh/id_runtime_docker`, installs the derived public key for `devd_alice`, and adds the developer login key to the workspace's `authorized_keys` file.
4. Bootstrap workspace Docker context:
   - `bash scripts/platform/bootstrap-workspace-context.sh --workspace-user dev --runtime-user alice --host docker-host.internal`
5. Confirm sshpiper routing entry for user exists in `infra/sshpiper/sshpiper.yaml`.

## Validation Checklist (Per User)

- `sudo -iu devd_alice docker info` shows rootless mode enabled.
- `ssh devd_alice@host id` does not produce an interactive shell.
- `ssh alice@gateway 'docker run --rm hello-world >/dev/null'` works.
- `ssh alice@gateway` lands in `ws_alice` workspace.
- File created in `/home/dev` survives workspace restart.

## Updating Existing User

1. Re-run `create-runtime-user.sh` (idempotent).
2. Re-run `setup-rootless-docker.sh` after package upgrades.
3. Re-run `provision-workspace.sh up ...` to reconcile runtime access or update image.
4. Re-run context bootstrap script if host or key changed.

## Offboarding

1. Disable and archive runtime account:
   - `bash scripts/platform/remove-runtime-user.sh alice --retention-days 30`
2. Remove workspace container (preserve data by default):
   - `bash scripts/platform/provision-workspace.sh remove alice`
3. Optional full purge after retention:
   - `bash scripts/platform/provision-workspace.sh remove alice --purge`
   - `bash scripts/platform/remove-runtime-user.sh alice --purge-now`
4. Remove sshpiper routing and associated keys.

## Pilot Rollout Sequence

1. Select 1-2 users.
2. Execute onboarding end-to-end.
3. Run `tests/smoke/platform-smoke.sh` and `tests/smoke/policy-smoke.sh`.
4. Collect feedback on SSH UX, devcontainer UX, and docs quality.
5. Tune defaults, then approve broader rollout.

## Go-Live Gate

- Complete every item in `docs/runbooks/pilot-checklist.md`.
- Require explicit security and platform-owner signoff before expanding beyond pilot users.
