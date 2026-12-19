# InfraForge Toolchain and Host Baseline

**Status:** Step 1.1 host inventory recorded on 2026-12-18 UTC. Step 1.2 (tool install and exact pins) has **not** run yet and is blocked on the current host; see [Execution blockers](#execution-blockers-and-unblock-steps).

**Related decisions:** ADR-0001 (local-first, `kind`-only target), ADR-0002 (6 GB baseline / 4 GB constrained profile), ADR-0014 (exact version pinning, no `latest` tags).

## Host baseline (Step 1.1)

Raw output: [`docs/evidence/phase-1/1.1-host-inventory.txt`](evidence/phase-1/1.1-host-inventory.txt).

Repository baseline commit: `ee36770ffb38c8b5583b294529148df36453c493`. The working tree was clean before Step 1.1 edits began. The evidence file records the tree as dirty because the Step 1.1 artifacts were still uncommitted when the inventory was captured. Values below are what this host actually reported at capture time; no tools or cluster were created by this step.

| Field | Observed | Requirement / interpretation |
|-------|----------|------------------------------|
| Execution environment | Git Bash / MSYS2 (`MINGW64_NT-10.0-26300`, bash 5.3.15) on Microsoft Windows 11 Pro 10.0.26300, `x86_64` | The plan requires bash on native Linux (Debian/Ubuntu or RHEL family) or WSL2. **Blocked on this host:** Git Bash on Windows is not a supported execution environment for cluster steps. |
| RAM | 7.76 GiB (7,948 MiB) total physical host RAM reported by Windows; about 1.5 GiB available at capture | Total RAM meets the 6 GB working baseline (and 4 GB constrained minimum), but free memory was low at capture. **RAM visible to Docker is unknown/unavailable** because Docker is not installed. Re-measure `free -h` and Docker `MemTotal` inside the supported environment. |
| Disk (repository filesystem) | 464.98 GiB total, 55.71 GiB available at capture | Sufficient for pinned images, `kind` nodes, and text evidence. Large binaries and media stay out of Git per the evidence policy. |
| Container runtime | `docker` not found; no Docker CLI, Engine, or daemon | **Blocker for Step 1.2+:** install and start Docker Engine (or Docker Desktop with WSL2 integration) and verify `docker info` exits 0. |
| WSL2 | Not installed (`wsl.exe --status` reports that the Windows Subsystem for Linux is not installed) | **Blocker:** install WSL2 with a Debian/Ubuntu or RHEL-family distro, or move to a native Linux host. |
| Hardware virtualization | `systeminfo` reports a hypervisor is detected (VBS running). CIM reports `HypervisorPresent=True`, `VirtualizationFirmwareEnabled=False`, `VMMonitorModeExtensions=False`, `SLAT=False` | Hardware virtualization for a Linux/WSL2 guest is **not demonstrated**. Enable/verify virtualization (including nested virtualization if this Windows host is itself a VM), or use native Linux. Do not assume WSL2 will work until re-checked. |
| Core toolchain found | `git 2.56.1`, `curl 8.23.0`; `docker`, `kubectl`, `kind`, `helm`, `jq`, `yq`, `go`, `kubeconform` are missing | Installation and exact pinning belong to Step 1.2 and were not performed here. |

### Native Linux vs WSL2: RAM visible to Docker

The plan's memory budget applies to the memory available to the containers that run the `kind` control plane and platform add-ons, not only to the physical RAM printed on the box.

- **Native Linux (Debian/Ubuntu or RHEL family):** run all commands directly in bash on the Linux host. `free -h` or `/proc/meminfo` reports OS-visible RAM; `docker info --format '{{.MemTotal}}'` reports the memory visible to the Docker daemon. Both should meet at least the 4 GB constrained minimum, with 6 GB as the working baseline.
- **WSL2 on Windows:** run all commands inside the WSL2 distro, not in Git Bash, `cmd.exe`, or PowerShell. `free -h` reports the memory allocated to the WSL2 VM, which can be lower than the Windows host's physical RAM because of `.wslconfig` or Docker Desktop VM limits. Docker may be Docker Engine inside WSL2 or Docker Desktop with WSL2 integration; in either case verify `docker info` from the WSL2 shell and record `docker info --format '{{.MemTotal}}'` as the memory visible to Docker. If that value is below 4 GB, adjust the WSL2/Docker memory configuration or use native Linux before continuing.
- **Current host:** physical RAM is 7.76 GiB, but RAM visible to Docker cannot be measured until a supported Linux/WSL2 environment with Docker exists. ADR-0002's resource decision is unchanged; the open question is the Docker-visible allocation.

## Execution blockers and unblock steps

Step 1.1 recorded the baseline and created the inventory helper. No cluster, workload, platform, or IaC artifacts were created. **Do not start Step 1.2 on this Git Bash/Windows host.**

To unblock Step 1.2:

1. Move to a native Linux host (Debian/Ubuntu or RHEL family) or install WSL2 with a supported Linux distro, and run the repository from bash inside that Linux environment. Confirm hardware virtualization is available to WSL2 if using WSL2.
2. Install/start Docker Engine (or enable Docker Desktop WSL2 integration). Verify `docker info` succeeds and record `docker info --format '{{.MemTotal}}'`.
3. Re-run the inventory inside the new environment and update this baseline and evidence:
   ```bash
   cd "$(git rev-parse --show-toplevel)"
   bash scripts/verify-tools.sh --inventory | tee docs/evidence/phase-1/1.1-host-inventory.txt
   ```
4. Proceed to Step 1.2 only after the supported host, virtualization, Docker, and memory checks are satisfied.

## Verification helper contract

`scripts/verify-tools.sh` has two modes:

- `--inventory` prints commit, UTC timestamp, environment, OS, kernel, architecture, RAM, RAM visible to Docker, disk, container runtime, virtualization, repository state, core tool status, and any `Blocker:` findings. It does not require the toolchain to be installed and does not create cluster resources.
- `--strict` sources `scripts/versions.env`, checks every pinned command's installed version, verifies the Docker daemon is reachable, and requires `KIND_NODE_IMAGE` to be digest-pinned. It fails closed with exit code 1 and prints each mismatch. `--strict` currently exits 1 because `scripts/versions.env` is created in Step 1.2; that is expected for Step 1.1.

### Pins required by `--strict` (to be populated in Step 1.2)

Step 1.2 must verify each version exists before writing it to `scripts/versions.env`, record the verification evidence, and document install notes for Debian/Ubuntu, RHEL family, and WSL2. No pin values are invented in Step 1.1.

| Component | Variable in `scripts/versions.env` | Expected format |
|-----------|------------------------------------|-----------------|
| Git | `GIT_VERSION` | Exact semantic version reported by `git --version`, without vendor `.windows.N` suffix |
| Docker Engine | `DOCKER_VERSION` | Exact version reported by `docker --version` |
| kubectl | `KUBECTL_VERSION` | Exact `gitVersion` from `kubectl version --client -o yaml` (leading `v` accepted) |
| kind | `KIND_VERSION` | Exact version from `kind version` (leading `v` accepted) |
| kind node image | `KIND_NODE_IMAGE` | Image reference ending in `@sha256:<64 lowercase hex characters>`; never a `latest` tag |
| Helm | `HELM_VERSION` | Exact version from `helm version --short`, before any `+g...` build metadata (leading `v` accepted) |
| jq | `JQ_VERSION` | Exact version from `jq --version` |
| yq | `YQ_VERSION` | Exact version from `yq --version` (leading `v` accepted) |
| curl | `CURL_VERSION` | Exact version from the `curl <version>` line of `curl --version` |
| Go | `GO_VERSION` | Exact version from `go version` (leading `v` / `go` prefix accepted) |
| kubeconform | `KUBECONFORM_VERSION` | Exact version from `kubeconform -v` (leading `v` accepted) |

Additional tools added by later phases (`trivy`, `actionlint`, `gh`, `cosign`, `syft`, `argocd`, `kubeseal`, `tofu`, `promtool`, `k6`, `task`, and Helm charts/images) must follow the same pattern: verify the release exists, pin the exact version or digest in `scripts/versions.env`, document it here, and never use `latest`.

## Step status

- **Step 1.1:** Complete on 2026-12-18 UTC (host inventory recorded; repository baseline clean before edits; verification helper created and syntax-checked).
- **Step 1.2:** Not started — blocked on this host until the execution blockers above are resolved. Next step after unblock: install and pin the core toolchain, populate `scripts/versions.env`, and make `bash scripts/verify-tools.sh --strict` pass.
