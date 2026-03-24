# Pilot Rollout Checklist

## Pilot Scope

- Select 1-2 internal users with active daily development needs.
- Include at least one user running Dev Containers with database/service dependencies.

## Preparation

- [ ] Security model and guardrails docs reviewed.
- [ ] Runtime account scripts and rootless setup scripts available on host.
- [ ] Workspace image built and tagged.
- [ ] sshpiper routing deployed and reachable.
- [ ] Policy enforcer timer and event collector service templates installed.

## Per-User Onboarding

- [ ] `create-runtime-user.sh` completed.
- [ ] `setup-rootless-docker.sh` completed and rootless verified.
- [ ] Restricted daemon key installed.
- [ ] Workspace container provisioned with persistent home volume.
- [ ] Workspace Docker context bootstrapped and selected.
- [ ] User can SSH through gateway into workspace.

## Acceptance Checks

- [ ] `tests/smoke/policy-smoke.sh` passes.
- [ ] `tests/smoke/platform-smoke.sh` passes for each pilot user.
- [ ] Workspace `sudo` works without host root exposure.
- [ ] Docker commands run against host rootless daemon.
- [ ] User home data persists across workspace restart.
- [ ] Runtime account cannot open interactive shell.
- [ ] Two pilot users run local services without host port collisions.

## Feedback and Tuning

- [ ] Collect user feedback on setup friction and daily workflow.
- [ ] Tune port forwarding defaults and devcontainer template.
- [ ] Update runbooks to address unclear or missing steps.

## Go-Live Decision

- [ ] Security owner signoff
- [ ] Platform owner signoff
- [ ] Developer experience signoff

Go live only after all acceptance checks and signoffs are complete.
