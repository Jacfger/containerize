# GPU Enablement Runbook

## Policy

GPU and kernel driver installation is host-admin work. It is not performed inside user workspaces.

## Host Requirements (NVIDIA)

1. Install verified NVIDIA host driver.
2. Install NVIDIA Container Toolkit on host.
3. Validate host runtime:
   - `nvidia-smi`
   - `docker run --rm --gpus all nvidia/cuda:12.4.1-base-ubuntu22.04 nvidia-smi`

## Runtime Account Requirements

- Only approved runtime users get GPU access.
- Keep per-user daemon isolation even when enabling GPU workloads.
- Do not grant access to shared rootful daemon as a shortcut.

## Workspace and Devcontainer Guidance

- Use project-level compose or devcontainer settings to request GPUs only when needed.
- Avoid globally enabling GPU for all users.
- Document expected CUDA/toolkit versions in each team repository.

## Troubleshooting

- If `nvidia-smi` fails on host, stop and fix host driver/toolkit first.
- If container cannot see GPUs, verify daemon runtime config and user eligibility.
- For workloads requiring frequent custom kernel module work, use dedicated VMs instead of shared platform host.
