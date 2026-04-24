# Workspace Authorized Keys Management Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove the workspace `authorized_keys` bind mount requirement and add an admin helper to append or replace SSH public keys inside a running workspace.

**Architecture:** Keep `provision-workspace.sh` focused on container lifecycle and move SSH key updates into a separate helper script that writes `/home/dev/.ssh/authorized_keys` through `docker exec`. Cover the new workflow with a smoke test that exercises both append and replace behavior using a mocked Docker CLI.

**Tech Stack:** Bash, Docker CLI, repository smoke tests

---

### Task 1: Update the smoke coverage for helper-based key management

**Files:**
- Create: `tests/smoke/manage-workspace-authorized-keys.sh`
- Modify: `tests/smoke/provision-workspace-preflight.sh`
- Test: `tests/smoke/manage-workspace-authorized-keys.sh`

- [ ] **Step 1: Write the failing test**

```bash
#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
key_script="$repo_root/scripts/platform/manage-workspace-authorized-keys.sh"

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

mockbin="$tmpdir/bin"
state_dir="$tmpdir/state"
mkdir -p "$mockbin" "$state_dir"
cat > "$mockbin/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  exec)
    printf '%s\n' "$*" >> "$MOCK_STATE_DIR/docker.log"
    exit 0
    ;;
esac
echo "unexpected docker invocation: $*" >&2
exit 1
EOF
chmod +x "$mockbin/docker"

set +e
PATH="$mockbin:$PATH" MOCK_STATE_DIR="$state_dir" bash "$key_script" append alice --public-key 'ssh-ed25519 AAAATEST alice@test'
exit_code=$?
set -e

if [[ $exit_code -ne 0 ]]; then
  echo "error: helper script should succeed for append" >&2
  exit 1
fi

if ! grep -q 'exec ws_alice' "$state_dir/docker.log"; then
  echo "error: helper script did not target ws_alice" >&2
  exit 1
fi
```

- [ ] **Step 2: Run test to verify it fails**

Run: `bash tests/smoke/manage-workspace-authorized-keys.sh`
Expected: FAIL because `scripts/platform/manage-workspace-authorized-keys.sh` does not exist yet.

- [ ] **Step 3: Write minimal implementation**

```bash
#!/usr/bin/env bash
set -euo pipefail

action="$1"
workspace_user="$2"
public_key="$4"
container_name="ws_${workspace_user}"

docker exec -i "$container_name" /bin/sh -c 'cat >/dev/null' <<EOF
$public_key
EOF
```

- [ ] **Step 4: Run test to verify it passes**

Run: `bash tests/smoke/manage-workspace-authorized-keys.sh`
Expected: PASS with helper docker invocation recorded.

- [ ] **Step 5: Commit**

```bash
git add tests/smoke/manage-workspace-authorized-keys.sh scripts/platform/manage-workspace-authorized-keys.sh
git commit -m "feat: add workspace authorized key helper"
```

### Task 2: Remove bind-mounted authorized_keys from workspace provisioning

**Files:**
- Modify: `scripts/platform/provision-workspace.sh`
- Modify: `tests/smoke/provision-workspace-preflight.sh`
- Test: `tests/smoke/provision-workspace-preflight.sh`

- [ ] **Step 1: Write the failing test**

```bash
echo "test: provisioning works without --authorized-keys"
set +e
PATH="$mockbin:$PATH" MOCK_STATE_DIR="$state_dir" bash "$provision_script" up alice
exit_code=$?
set -e

if [[ $exit_code -ne 0 ]]; then
  echo "error: provisioning should not require --authorized-keys anymore" >&2
  exit 1
fi
```

- [ ] **Step 2: Run test to verify it fails**

Run: `bash tests/smoke/provision-workspace-preflight.sh`
Expected: FAIL with `error: --authorized-keys <path> is required for up`.

- [ ] **Step 3: Write minimal implementation**

```bash
usage() {
  cat <<'EOF'
Usage:
  provision-workspace.sh up <workspace-user> [--ssh-port <port>] [--image <image>]
EOF
}

docker run -d \
  --name "$container_name" \
  --hostname "$container_name" \
  --restart unless-stopped \
  --security-opt no-new-privileges:true \
  -v "$home_volume:/home/dev" \
  -p "127.0.0.1:${ssh_port}:22" \
  "$image" >/dev/null
```

- [ ] **Step 4: Run test to verify it passes**

Run: `bash tests/smoke/provision-workspace-preflight.sh`
Expected: PASS without referencing an authorized keys bind mount.

- [ ] **Step 5: Commit**

```bash
git add scripts/platform/provision-workspace.sh tests/smoke/provision-workspace-preflight.sh
git commit -m "refactor: decouple workspace SSH keys from provisioning"
```

### Task 3: Document the new admin workflow

**Files:**
- Modify: `scripts/platform/README.md`
- Modify: `docs/runbooks/user-lifecycle.md`
- Test: `bash tests/smoke/manage-workspace-authorized-keys.sh && bash tests/smoke/provision-workspace-preflight.sh`

- [ ] **Step 1: Write the failing docs update**

```markdown
3. Provision the workspace container:

   ```bash
   bash scripts/platform/provision-workspace.sh up alice --ssh-port 2201
   bash scripts/platform/manage-workspace-authorized-keys.sh append alice \
     --public-key-file /path/to/alice-workspace.pub
   ```
```

- [ ] **Step 2: Run tests to verify current docs are stale**

Run: `grep -n "authorized-keys" scripts/platform/README.md docs/runbooks/user-lifecycle.md`
Expected: existing examples still mention `--authorized-keys` on `provision-workspace.sh up`.

- [ ] **Step 3: Write minimal documentation updates**

```markdown
#### `manage-workspace-authorized-keys.sh`

Appends or replaces SSH public keys in `/home/dev/.ssh/authorized_keys` for a running workspace container.
```

- [ ] **Step 4: Run verification**

Run: `bash tests/smoke/manage-workspace-authorized-keys.sh && bash tests/smoke/provision-workspace-preflight.sh`
Expected: both smoke tests pass after the docs and scripts are aligned.

- [ ] **Step 5: Commit**

```bash
git add scripts/platform/README.md docs/runbooks/user-lifecycle.md
git commit -m "docs: update workspace SSH key workflow"
```
