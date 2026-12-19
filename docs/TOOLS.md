# InfraForge Toolchain and Host Baseline

**Status:** Steps 1.1 and 1.2 were re-verified inside WSL2 (Ubuntu 26.04.1 LTS) on 2026-12-19 UTC. `scripts/versions.env` pins the core toolchain and `bash scripts/verify-tools.sh --strict` exits 0. **Step 1.3 remains blocked:** the WSL2 VM and Docker see **3.71 GiB (3795 MiB)** RAM, below the 4 GiB constrained minimum in ADR-0002. See [Current blocker: Docker-visible RAM](#current-blocker-docker-visible-ram).

**Related decisions:** ADR-0001 (local-first, `kind`-only target), ADR-0002 (6 GB baseline / 4 GB constrained profile), ADR-0014 (exact version pinning, no `latest` tags).

## Host baseline (Step 1.1, re-verified in WSL2)

Raw output: [`docs/evidence/phase-1/1.1-host-inventory.txt`](evidence/phase-1/1.1-host-inventory.txt). Toolchain verification: [`docs/evidence/phase-1/1.2-toolchain.txt`](evidence/phase-1/1.2-toolchain.txt). The original blocked prerequisite check from the Windows/Git Bash host is preserved in [`docs/evidence/phase-1/1.2-blocked.txt`](evidence/phase-1/1.2-blocked.txt).

Repository baseline commit for the evidence captures: `0ef4767040b47ea14d63e0aee9d45c110c84e8ec`. The evidence files record the tree as dirty because the Step 1.1/1.2 artifacts were still uncommitted at capture time. Values below are what the supported WSL2 environment actually reported; no cluster was created.

| Field | Observed | Requirement / interpretation |
|-------|----------|------------------------------|
| Execution environment | WSL2 distro `Ubuntu-26.04` — Ubuntu 26.04.1 LTS (`resolute`), kernel `6.18.58.1-microsoft-standard-WSL2`, `x86_64`, bash `5.3.9(1)-release`; systemd is PID 1. WSL package version `3.0.5.0`. Repo working directory is on the Windows drive mounted into WSL (shared with the Git Bash workspace). | Supported bash environment (WSL2). Run all cluster/toolchain steps inside WSL2, never in Git Bash, `cmd.exe`, or PowerShell. |
| Windows host RAM | 7.76 GiB (8,334,503,936 bytes) physical RAM reported by Windows | Physical RAM meets the 6 GB working baseline, but the WSL2 VM allocation is what matters for containers. |
| RAM visible to WSL2 / Docker | **3.71 GiB (3795 MiB)** OS-visible; `docker info --format '{{.MemTotal}}'` reports **3,979,104,256 bytes (3.71 GiB / 3795 MiB)** | **Blocker for Step 1.3+:** below the 4 GiB constrained minimum (ADR-0002). `scripts/verify-tools.sh --inventory` reports `Blocker: RAM below the 4 GiB constrained minimum (3795 MiB reported)`. Increase the WSL2 memory allocation from Windows (not done in this pass) or use a native Linux host. |
| Disk (repository filesystem) | 464.98 GiB total, 63.84 GiB available on the repository filesystem at capture; WSL2 ext4 root had ~954 GiB available | Sufficient for the toolchain, pinned images, and text evidence. Large binaries and media stay out of Git. Native ext4 avoids `/mnt` I/O overhead; keep repo on its current path unless the project is intentionally moved. |
| Container runtime | Docker Engine `29.10.2`, build `57d3ebd` (native inside Ubuntu, not Docker Desktop); containerd `v2.4.3`; runc `v1.5.3`; cgroup v2; daemon active and enabled under systemd; `docker info` exits 0 without `sudo` (user is in the `docker` group) | Docker prerequisite for Steps 1.2+ is satisfied. |
| WSL2 networking | `/etc/wsl.conf` has `[boot] systemd=true` and `[network] generateResolvConf=false`; `/etc/resolv.conf` uses static DNS (`8.8.8.8`, `1.1.1.1`). DNS and HTTPS checks to GitHub, `dl.k8s.io`, `kind.sigs.k8s.io`, `get.helm.sh`, `go.dev`, `proxy.golang.org`, and `registry-1.docker.io` succeeded. | Network path works for downloads; one transient registry timeout was observed and a retry succeeded. Downloads are verified by SHA-256 before installation. |
| Hardware virtualization | WSL2 Linux VM runs under the Windows hypervisor and Docker containers can be executed; the previous Windows/Git Bash check's `VirtualizationFirmwareEnabled=False` CIM fields were not required for WSL2 to run here. | Hypervisor/WSL2 prerequisite is demonstrated by the running WSL2 VM and Docker Engine; remember this is a local learning environment, not hardened/exposed infrastructure. |
| Core toolchain found | `git 2.53.0` (`/usr/bin/git`), `curl 8.18.0` (`/usr/bin/curl`), `docker 29.10.2` (`/usr/bin/docker`); user-local installs in `$HOME/.local/bin`: `kubectl v1.37.0`, `kind v0.33.0`, `helm v4.3.3`, `jq 1.8.2`, `yq v4.55.1`, `go 1.27.5`, `kubeconform v0.8.0` | All Step 1.2 pinned tools are installed and match `scripts/versions.env`. The Step 1.1 inventory evidence shows `missing` for these because it was captured before Step 1.2 installation. |

### Native Linux vs WSL2: RAM visible to Docker

The plan's memory budget applies to the memory available to the containers that run the `kind` control plane and platform add-ons, not only to the physical RAM printed on the box.

- **Native Linux (Debian/Ubuntu or RHEL family):** run all commands directly in bash on the Linux host. `free -h` or `/proc/meminfo` reports OS-visible RAM; `docker info --format '{{.MemTotal}}'` reports the memory visible to the Docker daemon. Both should meet at least the 4 GB constrained minimum, with 6 GB as the working baseline.
- **WSL2 on Windows:** run all commands inside the WSL2 distro, not in Git Bash, `cmd.exe`, or PowerShell. `free -h` reports the memory allocated to the WSL2 VM, which can be lower than the Windows host's physical RAM because of `.wslconfig` limits or WSL defaults. Docker may be Docker Engine inside WSL2 or Docker Desktop with WSL2 integration; in either case verify `docker info` from the WSL2 shell and record `docker info --format '{{.MemTotal}}'`.
- **Current host:** WSL2 uses the default allocation of **3.71 GiB (3795 MiB)** on an 8 GB Windows host; no `.wslconfig` exists. This is below the 4 GB minimum. Do not start Step 1.3 until the WSL2 allocation is increased and re-verified, or a native Linux host with at least 4 GB (6 GB preferred) is used. ADR-0002's resource decision is unchanged; the resource gate blocks cluster creation, not the completed toolchain pin.

## Current blocker: Docker-visible RAM

Step 1.2's toolchain verification passes, but the host fails the Step 1.1 memory gate:

- Observed `free -h`: `Mem: 3.7Gi total` (`/proc/meminfo` `MemTotal: 3885844 kB`).
- Observed `docker info --format '{{.MemTotal}}'`: `3979104256` bytes = 3.71 GiB / 3795 MiB.
- `scripts/verify-tools.sh --inventory` emits `Blocker: RAM below the 4 GiB constrained minimum (3795 MiB reported)`.

To unblock Step 1.3 on this machine **from Windows** (not done here; the Windows host was left untouched):

1. Create or update `%UserProfile%\.wslconfig` with a larger WSL2 memory allocation, for example:
   ```ini
   [wsl2]
   memory=6GB
   ```
   Use at least 4 GB (the constrained profile); 6 GB is the working baseline. Leave enough memory for Windows.
2. From Windows, run `wsl --shutdown`, wait 8–10 seconds, then re-enter `Ubuntu-26.04`.
3. Inside WSL2, re-run the inventory and confirm there is no `Blocker:` line and `docker info --format '{{.MemTotal}}'` is at least ~4 GiB:
   ```bash
   cd "$(git rev-parse --show-toplevel)"
   bash scripts/verify-tools.sh --inventory | tee docs/evidence/phase-1/1.1-host-inventory.txt
   docker info --format 'MemTotal={{.MemTotal}}'
   ```
4. Do not begin Step 1.3 until that re-check passes and `bash scripts/verify-tools.sh --strict` still exits 0.

If you do not want to change the Windows host, use a native Linux host (Debian/Ubuntu or RHEL family) with 4–6 GB RAM and repeat the same checks there.

## Verification helper contract

`scripts/verify-tools.sh` has two modes:

- `--inventory` prints commit, UTC timestamp, environment, OS, kernel, architecture, RAM, RAM visible to Docker, disk, container runtime, virtualization, repository state, core tool status, and any `Blocker:` findings. It does not require the toolchain to be installed and does not create cluster resources.
- `--strict` sources `scripts/versions.env`, checks every pinned command's installed version, verifies the Docker daemon is reachable, and requires `KIND_NODE_IMAGE` to be digest-pinned. It fails closed with exit code 1 and prints each mismatch. The Step 1.2 run prints `verify_tools_strict=passed` and exits 0.

## Pinned toolchain (Step 1.2)

`scripts/versions.env` is the single source for these pins. Every version was confirmed against its upstream release endpoint before pinning; downloads were checked against their published SHA-256 checksum before installation. No pin uses `latest`.

| Component | Variable in `scripts/versions.env` | Pin | Verified source / installation |
|-----------|------------------------------------|-----|--------------------------------|
| Git | `GIT_VERSION` | `2.53.0` | Preinstalled Ubuntu package at `/usr/bin/git`; `git --version` reports `git version 2.53.0`. |
| Docker Engine | `DOCKER_VERSION` | `29.10.2` | Native Docker Engine installed in Ubuntu 26.04 from Docker's official apt repo during environment setup; `docker --version` reports `Docker version 29.10.2, build 57d3ebd`; daemon reachable. |
| kubectl | `KUBECTL_VERSION` | `v1.37.0` | `https://dl.k8s.io/release/v1.37.0/bin/linux/amd64/kubectl`; verified against `kubectl.sha256` (`6129359f4e1f3848a5572ccb0b26cf28b8ca08cef38c95a765b2f64a2c961a2f`). Installed to `$HOME/.local/bin/kubectl`. Pinned to match the Kubernetes 1.37 node image tested with kind v0.33.0. |
| kind | `KIND_VERSION` | `v0.33.0` | GitHub release `kubernetes-sigs/kind` `v0.33.0`; `kind-linux-amd64` verified against `kind-linux-amd64.sha256sum` (`aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d`). Installed to `$HOME/.local/bin/kind`. |
| kind node image | `KIND_NODE_IMAGE` | `kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5` | Published as the default prebuilt image in the kind `v0.33.0` release notes; `docker manifest inspect` resolves the digest to a manifest index containing `linux/amd64`. Digest-pinned, no tag-only or `latest` reference. |
| Helm | `HELM_VERSION` | `v4.3.3` | GitHub release `helm/helm` `v4.3.3` / `https://get.helm.sh/helm-v4.3.3-linux-amd64.tar.gz`; archive verified against its `.sha256sum` (`6cdf79e68da335e67f615c89c9ff090ff4733dbfef5ee8fd5f93ffbdd7460656`). Binary installed to `$HOME/.local/bin/helm`. |
| jq | `JQ_VERSION` | `1.8.2` | GitHub release `jqlang/jq` `jq-1.8.2`; `jq-linux-amd64` verified against `sha256sum.txt` (`b1c22172dd303f3be49e935aa56aa48a8b7a46e0bc838b4997d3bb451495870f`). Installed to `$HOME/.local/bin/jq`. |
| yq | `YQ_VERSION` | `v4.55.1` | GitHub release `mikefarah/yq` `v4.55.1`; `yq_linux_amd64` verified against the SHA-256 entry in the release's `checksums` file using `checksums_hashes_order` (`6e92be74575f4a03255b0aff9f7fcba37071a26c955387d4f62ca21ed4e190e9`). Installed to `$HOME/.local/bin/yq`. |
| curl | `CURL_VERSION` | `8.18.0` | Preinstalled Ubuntu package at `/usr/bin/curl`; `curl --version` reports `curl 8.18.0`. |
| Go | `GO_VERSION` | `1.27.5` | `https://go.dev/dl/go1.27.5.linux-amd64.tar.gz`; version and SHA-256 obtained from `https://go.dev/dl/?mode=json` (`174b28eaedab04ef98bf14ee72d24122d14f66fcde618c76028b61d9f88fff91`). Extracted to `$HOME/.local/go`; `go`/`gofmt` symlinked into `$HOME/.local/bin`. |
| kubeconform | `KUBECONFORM_VERSION` | `v0.8.0` | GitHub release `yannh/kubeconform` `v0.8.0`; `kubeconform-linux-amd64.tar.gz` verified against `CHECKSUMS` (`9bc2bffbf71f261128533edaf912153948b7ff238f9a531ae6d34466ec287883`). Installed to `$HOME/.local/bin/kubeconform`. |

Additional tools added by later phases (`trivy`, `actionlint`, `gh`, `cosign`, `syft`, `argocd`, `kubeseal`, `tofu`, `promtool`, `k6`, `task`, and Helm charts/images) must follow the same pattern: verify the release exists, pin the exact version or digest in `scripts/versions.env`, document it here, and never use `latest`.

## Install notes (Debian/Ubuntu, RHEL family, WSL2)

**What was actually executed in this verification:** installs were performed only on the WSL2 Ubuntu 26.04.1 LTS `x86_64` environment as an unprivileged user in the `docker` group, using user-local directories (`$HOME/.local/bin`, `$HOME/.local/go`) and SHA-256 verification of official `linux-amd64` release artifacts. `git`, `curl`, and Docker Engine were already present from the environment setup. The Debian/Ubuntu-native and RHEL-family notes below are documented install paths; they were not separately executed on other hosts.

### Common (Debian/Ubuntu and WSL2 Ubuntu)

1. Prerequisites (system packages; use `sudo` for package installs):
   - Debian/Ubuntu: `sudo apt-get update && sudo apt-get install -y git curl ca-certificates tar gzip`
   - Docker Engine: install from Docker's official apt repository for Ubuntu/Debian (as described in the WSL2/Docker setup handoff), enable/start `docker`, and add your user to the `docker` group. Verify with `docker info` (should exit 0). Do not use `curl | sh` installers or `latest`.
2. Create a user-local tool directory and put it on `PATH` (Ubuntu's default `~/.profile` adds `$HOME/.local/bin` when it exists; non-login shells may need `export PATH="$HOME/.local/bin:$PATH"`):
   ```bash
   mkdir -p "$HOME/.local/bin"
   export PATH="$HOME/.local/bin:$PATH"
   ```
3. For each pinned CLI below, download the exact versioned artifact, verify its published SHA-256 against the value in the table above (or the upstream `.sha256sum`/`CHECKSUMS` file), then `install -m 0755` it into `$HOME/.local/bin`:
   - kubectl: `https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl` + `.../kubectl.sha256`
   - kind: `https://github.com/kubernetes-sigs/kind/releases/download/${KIND_VERSION}/kind-linux-amd64` + `.../kind-linux-amd64.sha256sum`
   - Helm: `https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz` + `...tar.gz.sha256sum`; extract `linux-amd64/helm`
   - jq: `https://github.com/jqlang/jq/releases/download/jq-${JQ_VERSION}/jq-linux-amd64` + release `sha256sum.txt`
   - yq: `https://github.com/mikefarah/yq/releases/download/${YQ_VERSION}/yq_linux_amd64` + release `checksums` with `checksums_hashes_order` (extract the SHA-256 entry)
   - kubeconform: `https://github.com/yannh/kubeconform/releases/download/${KUBECONFORM_VERSION}/kubeconform-linux-amd64.tar.gz` + release `CHECKSUMS`
   - Use the exact pinned version in every URL; do not substitute `latest`. For a non-`x86_64` host, choose the matching upstream architecture asset and verify its checksum before installing (only `linux/amd64` was verified here).
4. Go:
   ```bash
   curl -fsSL --retry 5 -o /tmp/go.tar.gz "https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz"
   # Verify /tmp/go.tar.gz SHA-256 against the official go.dev/dl JSON entry before extracting.
   rm -rf "$HOME/.local/go"
   tar -C "$HOME/.local" -xzf /tmp/go.tar.gz
   ln -sfn "$HOME/.local/go/bin/go" "$HOME/.local/bin/go"
   ln -sfn "$HOME/.local/go/bin/gofmt" "$HOME/.local/bin/gofmt"
   ```
5. Re-run `source scripts/versions.env && bash scripts/verify-tools.sh --strict`; all checks must print `OK:` and the script must exit 0.

### RHEL family (documented path, not executed in this run)

1. Install prerequisites with `sudo dnf install -y git curl ca-certificates tar gzip`. Install Docker Engine from Docker's official RHEL-family `dnf` repository (`docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`, `docker-compose-plugin`), then `sudo systemctl enable --now docker`, add your user to the `docker` group, and re-login. Verify `docker info` exits 0.
2. Use the same user-local `$HOME/.local/bin` flow and exact pinned release artifacts/checksums as above. The `x86_64` host uses the `linux-amd64` assets listed in the table; verify a matching checksum before using another architecture.
3. On systems with SELinux enforcing, keep tools and the repo in user-writable locations as documented and do not weaken SELinux to make commands pass.
4. Re-run `source scripts/versions.env && bash scripts/verify-tools.sh --strict`.

### WSL2 specifics (verified environment)

1. Confirm you are inside WSL2, not Windows Git Bash: `printf '%s\n' "${WSL_DISTRO_NAME:-}"` should print the distro name (here `Ubuntu-26.04`), `uname -r` contains `microsoft`, and `ps -p 1 -o comm=` prints `systemd`.
2. Confirm Docker Engine is installed natively in the distro (not required: Docker Desktop), `systemctl is-active docker` prints `active`, and `docker info` succeeds. User membership in the `docker` group was confirmed with `id -nG` / `groups`.
3. Install/verify the pinned tools with the common steps above. In this environment system packages (`git`, `curl`) and Docker Engine were already installed; the remaining pinned binaries and Go were installed into `$HOME/.local/bin` / `$HOME/.local/go` after SHA-256 verification.
4. WSL2 memory is governed by `.wslconfig` on the Windows side (see [Current blocker](#current-blocker-docker-visible-ram)); re-run the inventory after any memory configuration change. The setup handoff also notes that `generateResolvConf=false` with static DNS in `/etc/resolv.conf` is the current networking configuration.

## Step status

- **Step 1.1:** Complete (2026-12-18 UTC; re-verified in WSL2 Ubuntu 26.04 on 2026-12-19 UTC). `bash -n scripts/verify-tools.sh`, the WSL2 inventory capture, the `OS:|RAM:|Disk:` grep, and `git diff --check` passed. The inventory records a memory blocker (`3795 MiB` < 4 GiB); no cluster was created.
- **Step 1.2:** Complete (2026-12-19 UTC). Toolchain pinned in `scripts/versions.env`; all required tools installed and checksum-verified; `source scripts/versions.env && bash scripts/verify-tools.sh --strict` exits 0 (`verify_tools_strict=passed`); evidence in [`docs/evidence/phase-1/1.2-toolchain.txt`](evidence/phase-1/1.2-toolchain.txt). **Step 1.3 remains blocked** until Docker-visible RAM meets the 4 GiB constrained minimum (6 GB baseline recommended).
