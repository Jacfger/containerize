# VS Code Dev Containers Workflow

## Goal

Use VS Code Remote SSH and Dev Containers with the workspace's Docker context so developers get fast container builds without host port collisions.

## Standard Flow

1. Connect from VS Code to gateway:
   - `Remote-SSH: Connect to Host...` -> `<user>@<gateway>`
2. Confirm you are in workspace container (`ws_<user>`).
3. Bootstrap Docker context once per workspace:
   - `bash scripts/platform/bootstrap-workspace-context.sh --runtime-user <user> --host <docker-host>`
4. Verify active context:
   - `docker context show` should be `host-rootless`.
5. Open project folder and run:
   - `Dev Containers: Reopen in Container`

## Port Policy (No Collisions)

- Do not hardcode host port publishes for common development services.
- Prefer `forwardPorts` in `.devcontainer/devcontainer.json`.
- When explicit publishing is required, bind to loopback and choose user-specific/high ports.
- Avoid global `ports:` blocks in shared compose files unless strictly required.

## Two-User Redis Example

- User A and User B each run Redis in their own rootless daemon context.
- Neither user needs fixed host `6379:6379` mapping.
- Each user forwards Redis port through VS Code from their own dev container session.
- Result: no host-level port conflict while both can debug locally.

## Recommended Verification

- `docker run --rm hello-world` succeeds from workspace shell.
- `docker info` reports the expected remote rootless daemon endpoint.
- Dev container build succeeds without requiring host docker.sock mount.
- Opening forwarded ports in VS Code works for application and database services.

## Troubleshooting

- If context fails, verify `/home/dev/.ssh/id_runtime_docker` exists, is `0600`, and that provisioning completed the forced-command installation for the runtime account.
- If container builds fail, run `docker context show` and ensure it is not `default`.
- If port forwarding fails, remove hardcoded publish mappings and rely on VS Code forwarding.
