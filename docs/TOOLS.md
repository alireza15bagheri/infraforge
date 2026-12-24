# InfraForge Toolchain and Host Baseline

**Status:** Steps 1.1–1.7 and 2.1 are complete inside WSL2 (Ubuntu 26.04.1 LTS) as of 2026-12-24 local / 2026-12-23 UTC; Phase 1 gate passed and is tagged `phase-1-baseline`. `scripts/versions.env` pins the core toolchain and image digests, and `bash scripts/verify-tools.sh --strict` exits 0 while also matching the `GO_BUILDER_IMAGE`/`RUNTIME_BASE_IMAGE` defaults in the `forge-api` Dockerfile. **Memory gate cleared:** after increasing the WSL2 allocation, WSL2 and Docker see **4.80 GiB (4919 MiB)** RAM, above the 4 GiB constrained minimum in ADR-0002 and below the 6 GB working baseline. Step 1.3 created the single-node `kind` cluster `infraforge` (context `kind-infraforge`); Step 1.4 pinned the digest-checked BusyBox smoke image, seeded `forge-dev` with restricted PSS labels, and passed the DNS smoke test; Step 1.5 added the Go 1.27.5 `forge-api` skeleton and smoke helper without adding new CLI tools; Step 1.6 loaded the image into kind and verified the raw deployment and port-forward smoke; Step 1.7 added and ran `scripts/verify-phase-1.sh` (`verify_phase_1=passed`) without adding new CLI tools. Step 2.1 replaced the basic Alpine image with a digest-pinned `golang:1.27.5` builder and `gcr.io/distroless/static-debian13:nonroot` runtime, static `CGO_ENABLED=0` binary, UID/GID `65532:65532`, OCI labels, and tightened `.dockerignore`; added `scripts/build-image.sh`; and verified build/static-link/shell-absence/smoke checks plus `git diff --check`. **Next step is 2.2** (build once, capture digest, deploy by digest). See [Memory gate re-check](#memory-gate-re-check), [Cluster baseline](#cluster-baseline-step-13), [`docs/evidence/phase-1/1.4-cluster-smoke.txt`](evidence/phase-1/1.4-cluster-smoke.txt), [`docs/evidence/phase-1/1.5-forge-api.txt`](evidence/phase-1/1.5-forge-api.txt), [`docs/evidence/phase-1/1.6-raw-deploy.txt`](evidence/phase-1/1.6-raw-deploy.txt), [`docs/evidence/phase-1/1.7-phase-1-verify.txt`](evidence/phase-1/1.7-phase-1-verify.txt), and [`docs/evidence/phase-2/2.1-hardened-image.txt`](evidence/phase-2/2.1-hardened-image.txt).

**Related decisions:** ADR-0001 (local-first, `kind`-only target), ADR-0002 (6 GB baseline / 4 GB constrained profile), ADR-0014 (exact version pinning, no `latest` tags).

## Host baseline (Step 1.1, re-verified in WSL2)

Raw output: [`docs/evidence/phase-1/1.1-host-inventory.txt`](evidence/phase-1/1.1-host-inventory.txt). Toolchain verification: [`docs/evidence/phase-1/1.2-toolchain.txt`](evidence/phase-1/1.2-toolchain.txt). The original blocked prerequisite check from the Windows/Git Bash host is preserved in [`docs/evidence/phase-1/1.2-blocked.txt`](evidence/phase-1/1.2-blocked.txt).

Repository baseline commit for the initial evidence captures: `0ef4767040b47ea14d63e0aee9d45c110c84e8ec`. The inventory was later re-captured at `15486c5bd4602e2bb14a41b23c760a4dd3a42477` after the WSL2 memory increase; its `Repository state:` line is dirty because the inventory file itself was being rewritten during capture. The toolchain evidence from `0ef4767` records the tree as dirty because the Step 1.1/1.2 artifacts were still uncommitted at capture time. Values below are what the supported WSL2 environment actually reported during Step 1.1; cluster creation is recorded under [Cluster baseline](#cluster-baseline-step-13).

| Field | Observed | Requirement / interpretation |
|-------|----------|------------------------------|
| Execution environment | WSL2 distro `Ubuntu-26.04` — Ubuntu 26.04.1 LTS (`resolute`), kernel `6.18.58.1-microsoft-standard-WSL2`, `x86_64`, bash `5.3.9(1)-release`; systemd is PID 1. WSL package version `3.0.5.0`. Repo working directory is on the Windows drive mounted into WSL (shared with the Git Bash workspace). | Supported bash environment (WSL2). Run all cluster/toolchain steps inside WSL2, never in Git Bash, `cmd.exe`, or PowerShell. |
| Windows host RAM | 7.76 GiB (8,334,503,936 bytes) physical RAM reported by Windows | Physical RAM meets the 6 GB working baseline, but the WSL2 VM allocation is what matters for containers. |
| RAM visible to WSL2 / Docker | **4.80 GiB (4919 MiB)** OS-visible; `docker info --format '{{.MemTotal}}'` reports **5,157,699,584 bytes (4.80 GiB / 4919 MiB)**; `free -h` shows `4.8Gi` total / `4.2Gi` available | **Meets the 4 GiB constrained minimum** (ADR-0002) and **is below the 6 GB working baseline**. `scripts/verify-tools.sh --inventory` reports `Blocker: none detected by inventory`. This is the re-check after the WSL2 allocation was increased from the earlier 3.71 GiB (3795 MiB); run Step 1.3 under the constrained profile and add one component at a time. |
| Disk (repository filesystem) | 464.98 GiB total, 63.84 GiB available on the repository filesystem at capture; WSL2 ext4 root had ~954 GiB available | Sufficient for the toolchain, pinned images, and text evidence. Large binaries and media stay out of Git. Native ext4 avoids `/mnt` I/O overhead; keep repo on its current path unless the project is intentionally moved. |
| Container runtime | Docker Engine `29.10.2`, build `57d3ebd` (native inside Ubuntu, not Docker Desktop); containerd `v2.4.3`; runc `v1.5.3`; cgroup v2; daemon active and enabled under systemd; `docker info` exits 0 without `sudo` (user is in the `docker` group) | Docker prerequisite for Steps 1.2+ is satisfied. |
| WSL2 networking | `/etc/wsl.conf` has `[boot] systemd=true` and `[network] generateResolvConf=false`; `/etc/resolv.conf` uses static DNS (`8.8.8.8`, `1.1.1.1`). DNS and HTTPS checks to GitHub, `dl.k8s.io`, `kind.sigs.k8s.io`, `get.helm.sh`, `go.dev`, `proxy.golang.org`, and `registry-1.docker.io` succeeded. | Network path works for downloads; one transient registry timeout was observed and a retry succeeded. Downloads are verified by SHA-256 before installation. |
| Hardware virtualization | WSL2 Linux VM runs under the Windows hypervisor and Docker containers can be executed; the previous Windows/Git Bash check's `VirtualizationFirmwareEnabled=False` CIM fields were not required for WSL2 to run here. | Hypervisor/WSL2 prerequisite is demonstrated by the running WSL2 VM and Docker Engine; remember this is a local learning environment, not hardened/exposed infrastructure. |
| Core toolchain found | `git 2.53.0` (`/usr/bin/git`), `curl 8.18.0` (`/usr/bin/curl`), `docker 29.10.2` (`/usr/bin/docker`); user-local installs in `$HOME/.local/bin`: `kubectl v1.37.0`, `kind v0.33.0`, `helm v4.3.3`, `jq 1.8.2`, `yq v4.55.1`, `go 1.27.5`, `kubeconform v0.8.0` | All Step 1.2 pinned tools are installed and match `scripts/versions.env`. The Step 1.1 inventory evidence shows `missing` for these because it was captured before Step 1.2 installation. |

### Native Linux vs WSL2: RAM visible to Docker

The plan's memory budget applies to the memory available to the containers that run the `kind` control plane and platform add-ons, not only to the physical RAM printed on the box.

- **Native Linux (Debian/Ubuntu or RHEL family):** run all commands directly in bash on the Linux host. `free -h` or `/proc/meminfo` reports OS-visible RAM; `docker info --format '{{.MemTotal}}'` reports the memory visible to the Docker daemon. Both should meet at least the 4 GB constrained minimum, with 6 GB as the working baseline.
- **WSL2 on Windows:** run all commands inside the WSL2 distro, not in Git Bash, `cmd.exe`, or PowerShell. `free -h` reports the memory allocated to the WSL2 VM, which can be lower than the Windows host's physical RAM because of `.wslconfig` limits or WSL defaults. Docker may be Docker Engine inside WSL2 or Docker Desktop with WSL2 integration; in either case verify `docker info` from the WSL2 shell and record `docker info --format '{{.MemTotal}}'`.
- **Current host:** WSL2 has a **4.80 GiB (4919 MiB)** allocation visible to both the VM and Docker; the earlier default allocation was 3.71 GiB (3795 MiB) and failed the gate. The current allocation meets the 4 GB constrained minimum but is below the 6 GB working baseline, so use the ADR-0002 constrained profile for Phase 1 and add one component at a time. ADR-0002's resource decision is unchanged.

## Memory gate re-check

The earlier host memory blocker was resolved by increasing the WSL2 allocation from Windows. Re-verified inside WSL2 on 2026-12-19 UTC:

- Observed `free -h`: `Mem: 4.8Gi total`, `4.2Gi available`, `Swap: 2.0Gi`.
- Observed `/proc/meminfo`: `MemTotal: 5036816 kB` = **4.80 GiB (4919 MiB)**.
- Observed `docker info --format '{{.MemTotal}}'`: `5157699584` bytes = **4.80 GiB (4919 MiB)**.
- `scripts/verify-tools.sh --inventory` emits `RAM: 4.80 GiB (4919 MiB) total (OS-visible)`, `RAM visible to Docker: 4.80 GiB (4919 MiB)`, and `Blocker: none detected by inventory`.
- `source scripts/versions.env && bash scripts/verify-tools.sh --strict` still prints `verify_tools_strict=passed` and exits 0.
- Ports 80 and 443 had no listeners inside WSL2 at re-check time (`ss -ltn`).

The raw re-check output is in [`docs/evidence/phase-1/1.1-host-inventory.txt`](evidence/phase-1/1.1-host-inventory.txt). The initial 3.71 GiB finding remains documented above and in the historical evidence (`docs/evidence/phase-1/1.2-toolchain.txt`). Raise the WSL2 allocation to at least 6 GB before adding platform components beyond the constrained profile; use `%UserProfile%\.wslconfig` (`[wsl2]` / `memory=6GB`) followed by `wsl --shutdown` and re-run the inventory if needed. If memory pressure or OOMKilled events appear under the constrained profile, stop, capture evidence, and reduce scope rather than weakening checks.

## Cluster baseline (Step 1.3)

Created on 2026-12-19 UTC from `platform/kind/kind-config.yaml` with `scripts/cluster-create.sh`; raw verification output is in [`docs/evidence/phase-1/1.3-kind-create.txt`](evidence/phase-1/1.3-kind-create.txt). The cluster was left running for Step 1.4.

- Cluster/context: `infraforge` / `kind-infraforge`.
- Node: one `control-plane` node `infraforge-control-plane`, Kubernetes `v1.37.0`, label `ingress-ready=true`, Ready.
- Node image: `KIND_NODE_IMAGE` from `scripts/versions.env` (`kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5`); `scripts/cluster-create.sh` fails if the image in the kind config differs from that pin.
- Port mappings: host `127.0.0.1:80` → node `80/tcp`, host `127.0.0.1:443` → node `443/tcp`; API server bound to `127.0.0.1` on a kind-chosen port. Localhost only.
- StorageClass: `standard` (`rancher.io/local-path`, default) is present.
- Environment namespace: `forge-dev` is Active with `pod-security.kubernetes.io/{enforce,audit,warn}=restricted` (Step 1.4); `BUSYBOX_IMAGE` in `scripts/versions.env` is pinned by digest.
- Memory observed after creation (constrained profile): 4.80 GiB (4919 MiB) total; `free -h` showed about 3.6 GiB available.
- Lifecycle: create, guarded delete, and recreate were exercised. `scripts/cluster-delete.sh --yes` requires `--yes`, refuses unless `kubectl config current-context` is exactly `kind-infraforge`, and was tested to refuse missing and wrong contexts. `scripts/cluster-create.sh` refuses duplicate clusters, port conflicts, a config/pin image mismatch, or an unreachable Docker daemon.

## Verification helper contract

`scripts/verify-tools.sh` has two modes:

- `--inventory` prints commit, UTC timestamp, environment, OS, kernel, architecture, RAM, RAM visible to Docker, disk, container runtime, virtualization, repository state, core tool status, and any `Blocker:` findings. It does not require the toolchain to be installed and does not create cluster resources.
- `--strict` sources `scripts/versions.env`, checks every pinned command's installed version, verifies the Docker daemon is reachable, and requires `KIND_NODE_IMAGE`, `BUSYBOX_IMAGE`, `GO_BUILDER_IMAGE`, and `RUNTIME_BASE_IMAGE` to be digest-pinned. It also requires the `GO_BUILDER_IMAGE` and `RUNTIME_BASE_IMAGE` defaults in `workloads/forge-api/Dockerfile` to exactly match `scripts/versions.env`. It fails closed with exit code 1 and prints each mismatch. The Step 1.2 run printed `verify_tools_strict=passed`; after Step 1.4 added `BUSYBOX_IMAGE`, `bash scripts/verify-tools.sh --strict` still exits 0 and prints `OK: KIND_NODE_IMAGE digest-pinned` and `OK: BUSYBOX_IMAGE digest-pinned`; after Step 2.1 added the builder/runtime pins, it also prints `OK: GO_BUILDER_IMAGE digest-pinned`, `OK: RUNTIME_BASE_IMAGE digest-pinned`, `OK: GO_BUILDER_IMAGE matches Dockerfile default`, and `OK: RUNTIME_BASE_IMAGE matches Dockerfile default`.

## Pinned toolchain and test images (Steps 1.2, 1.4, 2.1)

`scripts/versions.env` is the single source for these pins. Every version was confirmed against its upstream release endpoint before pinning; downloads were checked against their published SHA-256 checksum before installation. Container images are pinned by digest. No pin uses `latest`.

| Component | Variable in `scripts/versions.env` | Pin | Verified source / installation |
|-----------|------------------------------------|-----|--------------------------------|
| Git | `GIT_VERSION` | `2.53.0` | Preinstalled Ubuntu package at `/usr/bin/git`; `git --version` reports `git version 2.53.0`. |
| Docker Engine | `DOCKER_VERSION` | `29.10.2` | Native Docker Engine installed in Ubuntu 26.04 from Docker's official apt repo during environment setup; `docker --version` reports `Docker version 29.10.2, build 57d3ebd`; daemon reachable. |
| kubectl | `KUBECTL_VERSION` | `v1.37.0` | `https://dl.k8s.io/release/v1.37.0/bin/linux/amd64/kubectl`; verified against `kubectl.sha256` (`6129359f4e1f3848a5572ccb0b26cf28b8ca08cef38c95a765b2f64a2c961a2f`). Installed to `$HOME/.local/bin/kubectl`. Pinned to match the Kubernetes 1.37 node image tested with kind v0.33.0. |
| kind | `KIND_VERSION` | `v0.33.0` | GitHub release `kubernetes-sigs/kind` `v0.33.0`; `kind-linux-amd64` verified against `kind-linux-amd64.sha256sum` (`aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d`). Installed to `$HOME/.local/bin/kind`. |
| kind node image | `KIND_NODE_IMAGE` | `kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5` | Published as the default prebuilt image in the kind `v0.33.0` release notes; `docker manifest inspect` resolves the digest to a manifest index containing `linux/amd64`. Digest-pinned, no tag-only or `latest` reference. |
| BusyBox smoke image (Step 1.4) | `BUSYBOX_IMAGE` | `busybox:1.38.0@sha256:850f8d5ddea5167d5818f023fbbf809d9dcffc9d3c844e597e26b27b401ab7d5` | Docker Hub official `library/busybox` tag `1.38.0`; the Docker Hub tag API reported manifest-index digest `sha256:850f8d5d…` and `docker pull` resolved the same digest (`linux/amd64`). Digest-pinned, no `latest` reference. |
| Go builder image (Step 2.1) | `GO_BUILDER_IMAGE` | `golang:1.27.5@sha256:3e9fdd830830e9c6005d172aefd8a14aa1fd193c9975c6cb244b7810173f6d1a` | Docker Hub official `library/golang` tag `1.27.5`; on 2026-12-23 UTC `docker buildx imagetools inspect golang:1.27.5 --format '{{json .Manifest}}'` reported an OCI image index with digest `sha256:3e9fdd83…f6d1a` matching the pin, and the Dockerfile build resolved the same digest. Digest-pinned, no `latest` reference. |
| Runtime base image (Step 2.1) | `RUNTIME_BASE_IMAGE` | `gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5` | Google distroless `static-debian13:nonroot`; on 2026-12-23 UTC `docker buildx imagetools inspect gcr.io/distroless/static-debian13:nonroot --format '{{json .Manifest}}'` reported an OCI image index with digest `sha256:8ce6dd87…79b5` matching the pin, and the Dockerfile build resolved the same digest. Shell-free runtime running as UID/GID 65532; digest-pinned, no `latest` reference. |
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
4. WSL2 memory is governed by `.wslconfig` on the Windows side (see [Memory gate re-check](#memory-gate-re-check)); re-run the inventory after any memory configuration change. The setup handoff also notes that `generateResolvConf=false` with static DNS in `/etc/resolv.conf` is the current networking configuration.

## Step status

- **Step 1.1:** Complete (2026-12-18 UTC; re-verified in WSL2 Ubuntu 26.04 on 2026-12-19 UTC). `bash -n scripts/verify-tools.sh`, the WSL2 inventory capture, the `OS:|RAM:|Disk:` grep, and `git diff --check` passed. The inventory was re-captured after the WSL2 memory increase and reports `Blocker: none detected by inventory` at **4.80 GiB (4919 MiB)**; no cluster existed at that baseline capture.
- **Step 1.2:** Complete (2026-12-19 UTC). Toolchain pinned in `scripts/versions.env`; all required tools installed and checksum-verified; `source scripts/versions.env && bash scripts/verify-tools.sh --strict` exits 0 (`verify_tools_strict=passed`); evidence in [`docs/evidence/phase-1/1.2-toolchain.txt`](evidence/phase-1/1.2-toolchain.txt). The earlier RAM blocker is cleared and Step 1.3 passed under the ADR-0002 constrained profile (4.80 GiB is above the 4 GiB minimum and below the 6 GB working baseline).
- **Step 1.3:** Complete (2026-12-19 UTC). Added the digest-pinned single-node kind config and guarded create/delete scripts; created cluster `infraforge` with context `kind-infraforge`, node `infraforge-control-plane` Ready at Kubernetes `v1.37.0`, `/readyz` `ok`, and default `standard` StorageClass. Delete/recreate lifecycle and context guards passed; evidence in [`docs/evidence/phase-1/1.3-kind-create.txt`](evidence/phase-1/1.3-kind-create.txt). Step 1.4 subsequently ran on this cluster.
- **Step 1.4:** Complete (2026-12-20 local / 2026-12-19 UTC). Pinned `BUSYBOX_IMAGE` (`busybox:1.38.0@sha256:850f8d5d…`) in `scripts/versions.env` and updated `scripts/verify-tools.sh --strict` to require both image digest pins (`verify_tools_strict=passed`). Added `platform/namespaces/forge-dev.yaml` with restricted PSS `enforce`/`audit`/`warn` labels; `kubeconform -strict` reported 1 valid resource; `forge-dev` was created and labels verified. A digest-pinned DNS smoke pod resolved `kubernetes.default.svc.cluster.local` and reached `Succeeded`; the pod was deleted and `storageclass standard` verified. The initial smoke attempt failed during CoreDNS startup after a WSL/Docker restart and passed on retry after waiting for `/readyz` `ok` and CoreDNS Ready; evidence in [`docs/evidence/phase-1/1.4-cluster-smoke.txt`](evidence/phase-1/1.4-cluster-smoke.txt). Step 1.5 followed.
- **Step 1.5:** Complete (2026-12-21). Added the Go 1.27.5 `forge-api` service with unit tests, a basic PSS-compatible Dockerfile, raw manifests, and `scripts/smoke-workload.sh`; `gofmt`, `go test ./...`, `go vet ./...`, `go mod verify`, Docker build/run, endpoint and `/chaos` checks, `kubeconform`, and manifest assertions passed. No new CLI tools or version pins were required; the Prometheus client module is pinned in `workloads/forge-api/go.mod`/`go.sum`. Evidence: [`docs/evidence/phase-1/1.5-forge-api.txt`](evidence/phase-1/1.5-forge-api.txt). Step 1.6 followed.
- **Step 1.6:** Complete (2026-12-22). Loaded `forge-api:0.1.0` into the `infraforge` kind node, applied the raw Deployment/Service to `forge-dev`, and verified a 1/1 rollout plus live restricted-PSS security-context assertions. Port-forward `/healthz`, `/readyz`, `/version`, `/`, `/metrics`, `/chaos` 404, and `scripts/smoke-workload.sh` checks passed; the deployment remains running for Step 1.7. No new CLI tools were added. Evidence: [`docs/evidence/phase-1/1.6-raw-deploy.txt`](evidence/phase-1/1.6-raw-deploy.txt). Next step was 1.7.
- **Step 1.7:** Complete (2026-12-23 local / 2026-12-22 UTC). Added `scripts/verify-phase-1.sh`; `bash -n`, the live gate (`verify_phase_1=passed`), and `git diff --check` passed, and `scripts/verify-tools.sh --strict` was re-run at the end of Phase 1 (`verify_tools_strict=passed`). Final actual versions match the pins above: Ubuntu 26.04.1 LTS (WSL2, Linux 6.18.58.1-microsoft-standard-WSL2 x86_64), 4919 MiB Docker-visible RAM, Docker Engine 29.10.2, kubectl v1.37.0, kind v0.33.0, Helm v4.3.3, jq 1.8.2, yq v4.55.1, curl 8.18.0, Go 1.27.5, kubeconform v0.8.0, git 2.53.0; kind node `kindest/node:v1.37.0@sha256:a1ed56cf…ae5` and smoke image `busybox:1.38.0@sha256:850f8d5d…7d5`. The annotated tag `phase-1-baseline` marks the Phase 1 commit. Evidence: [`docs/evidence/phase-1/1.7-phase-1-verify.txt`](evidence/phase-1/1.7-phase-1-verify.txt). **Next step is 2.1** (harden the Dockerfile and build context).
- **Step 2.1:** Complete (2026-12-24 local / 2026-12-23 UTC; verified in WSL2 Ubuntu 26.04). Added `GO_BUILDER_IMAGE` (`golang:1.27.5@sha256:3e9fdd83…f6d1a`) and `RUNTIME_BASE_IMAGE` (`gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87…79b5`) to `scripts/versions.env`, hardened `workloads/forge-api/Dockerfile` and `.dockerignore`, added `scripts/build-image.sh`, and extended `scripts/verify-tools.sh --strict` to enforce the new digest pins and Dockerfile defaults. Verified remote tag-to-digest resolution, `bash -n`, `verify-tools.sh --strict`, `gofmt`, `go test -count=1 ./...`, `go vet ./...`, `go mod verify`, the plan's `docker build --pull=false --build-arg VERSION=0.2.0 -t forge-api:0.2.0 workloads/forge-api` and inspect checks (`User=65532:65532`, OCI version label `0.2.0`), `/bin/sh` probe exit `127` (absent), build-stage `ldd` static-binary check, local container smoke and `scripts/smoke-workload.sh`, `scripts/build-image.sh --tag 2.1-script-test`, and `git diff --check`. Observed local image `forge-api:0.2.0` size `23,282,585` bytes; RAM observed at capture: `5926 MiB` OS-visible / Docker `MemTotal=6214656000` bytes (the historical Step 1.1 memory gate measurement remains recorded above). Cluster and raw Deployment unchanged until Step 2.2. Evidence: [`docs/evidence/phase-2/2.1-hardened-image.txt`](evidence/phase-2/2.1-hardened-image.txt). **Next step is 2.2** (build once, capture digest, deploy by digest).
