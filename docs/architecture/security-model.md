# Security Model: Isolated Dev Workspace Platform

## Scope

This document defines trust assumptions, security boundaries, and residual risks for the workspace platform where users SSH into per-user containers and run Docker workloads through per-user rootless host daemons.

## Trust Assumptions

- Users are trusted internal developers, but not trusted with host root access.
- Platform administrators are trusted to provision host OS, kernel drivers, and base infrastructure.
- Workspace images and platform scripts are treated as controlled artifacts and must be code-reviewed before rollout.
- Source registries and package mirrors may still present supply-chain risk.

## Security Objectives

- Users can run `sudo` inside their own workspace container.
- Users cannot gain direct host root filesystem access.
- Users cannot reach a shared rootful Docker daemon.
- User Docker activity remains isolated per runtime account.

## Architecture Boundaries

1. SSH ingress is handled by `sshpiper`, which routes users to `ws_<user>` containers.
2. Workspace containers run as isolated Linux namespaces with a persistent `/home/dev` volume.
3. Docker CLI in the workspace uses an SSH Docker context to connect to `devd_<user>` rootless daemons on the host.
4. Runtime SSH access for `devd_*` accounts is restricted to a forced command (`docker system dial-stdio`) and must never allow a general shell.

## Hard Restrictions

- No mount of host `/var/run/docker.sock` into user workspaces.
- No direct SSH shell access to runtime accounts.
- No user access to a shared rootful host daemon.
- No privileged workspaces and no host-root bind mounts.

## Threats Considered

- Container escape attempts from workspace containers.
- Lateral movement through shared daemon access.
- Abuse of high-risk Docker flags (`--privileged`, host namespace joins, root binds).
- Data exfiltration or tampering through weak SSH policy.
- Resource exhaustion (CPU, memory, disk, process limits).

## Residual Risk

The platform intentionally keeps developer velocity high, so some risk remains:

- **Supply chain risk:** malicious images or package dependencies can still execute user-space code.
- **Denial-of-service risk:** users can consume excessive resources without strict quotas and cleanup.
- **Insider misuse risk:** trusted users can still misuse allowed capabilities within their scope.

Mitigations include policy enforcement scripts, runtime quotas, audit logging, and periodic review of allowed behavior.

## Out of Scope

- Host kernel driver installation from inside user workspaces.
- Guaranteeing safety against zero-day kernel/container runtime vulnerabilities.
