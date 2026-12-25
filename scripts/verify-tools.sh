#!/usr/bin/env bash
# InfraForge tool verification and host inventory helper.
#
# Usage:
#   scripts/verify-tools.sh --inventory
#   scripts/verify-tools.sh --strict
#
# --inventory always reports the observed host baseline and never creates
# cluster resources. --strict sources scripts/versions.env and exits non-zero
# on any missing/mismatched pinned toolchain component or unpinned image.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
VERSIONS_FILE="$REPO_ROOT/scripts/versions.env"

usage() {
  cat <<'EOF'
Usage: scripts/verify-tools.sh --inventory | --strict

  --inventory  Record OS, architecture, RAM, disk, virtualization, container
               runtime, repository state, and core tool availability.
  --strict     Source scripts/versions.env and fail unless every pinned tool is
               installed at its exact pinned version and the Docker daemon is
               reachable. Also requires KIND_NODE_IMAGE, BUSYBOX_IMAGE,
               GO_BUILDER_IMAGE, and RUNTIME_BASE_IMAGE to be digest-pinned and
               the forge-api Dockerfile base defaults to match the builder and
               runtime pins.

Pinned variables read by --strict (exact versions, optional leading "v"):
  GIT_VERSION DOCKER_VERSION KUBECTL_VERSION KIND_VERSION KIND_NODE_IMAGE
  HELM_VERSION JQ_VERSION YQ_VERSION CURL_VERSION GO_VERSION KUBECONFORM_VERSION
  TRIVY_VERSION BUSYBOX_IMAGE GO_BUILDER_IMAGE RUNTIME_BASE_IMAGE

  KIND_NODE_IMAGE, BUSYBOX_IMAGE, GO_BUILDER_IMAGE, and RUNTIME_BASE_IMAGE must
  all be pinned by digest. GO_BUILDER_IMAGE and RUNTIME_BASE_IMAGE defaults in
  workloads/forge-api/Dockerfile must exactly match scripts/versions.env.
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

normalize_version() {
  printf '%s' "${1:-}" | tr -d '\r\n' \
    | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//; s/^[vV]//; s/^go([0-9])/\1/; s/\+.*$//'
}

extract_version() {
  local cmd="$1"
  case "$cmd" in
    git)
      git --version 2>/dev/null \
        | sed -nE '1s/^git version ([0-9]+(\.[0-9]+)*).*/\1/p'
      ;;
    docker)
      docker --version 2>/dev/null \
        | sed -nE '1s/^Docker version ([0-9]+(\.[0-9]+)*).*/\1/p'
      ;;
    kubectl)
      kubectl version --client -o yaml 2>/dev/null \
        | awk '/^[[:space:]]*gitVersion:/ && !found {print $2; found=1}'
      ;;
    kind)
      kind version 2>/dev/null | awk 'NR==1 {print $2}'
      ;;
    helm)
      helm version --short 2>/dev/null | sed -nE '1s/^([^+]+).*/\1/p'
      ;;
    jq)
      jq --version 2>/dev/null \
        | sed -nE '1s/^jq-?([0-9][^[:space:]]*).*/\1/p'
      ;;
    yq)
      yq --version 2>/dev/null \
        | sed -nE '1s/.* version ([^[:space:]]+).*/\1/p'
      ;;
    curl)
      curl --version 2>/dev/null \
        | awk '/^curl / && !found {print $2; found=1}'
      ;;
    go)
      go version 2>/dev/null \
        | sed -nE '1s/^go version go([^[:space:]]+).*/\1/p'
      ;;
    kubeconform)
      kubeconform -v 2>/dev/null \
        | awk 'NR==1 {for (i=1; i<=NF; i++) if ($i ~ /^v?[0-9]+\.[0-9]+/) {gsub(/^v/, "", $i); print $i; break}}'
      ;;
    trivy)
      trivy --version 2>/dev/null \
        | awk '/^Version:/ {print $2; exit}'
      ;;
    *)
      return 1
      ;;
  esac
}

is_wsl() {
  if [ -n "${WSL_DISTRO_NAME:-}" ]; then
    return 0
  fi
  if [ -r /proc/sys/fs/binfmt_misc/WSLInterop ] || [ -r /proc/sys/fs/binfmt_misc/WSLInterop-late ]; then
    return 0
  fi
  case "$(uname -r 2>/dev/null || true)" in
    *[Mm]icrosoft*|*WSL*) return 0 ;;
  esac
  return 1
}

is_windows_bash() {
  case "${UNAME_S:-}" in
    MINGW*|MSYS*|CYGWIN*) return 0 ;;
  esac
  return 1
}

win_ps() {
  command -v powershell.exe >/dev/null 2>&1 || return 0
  powershell.exe -NoProfile -NonInteractive -Command "$1" 2>/dev/null \
    | tr -d '\r' | sed -n '1p' || true
}

read_os_pretty() {
  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    printf '%s' "${PRETTY_NAME:-${NAME:-Linux}}"
  else
    printf '%s' "Linux"
  fi
}

run_inventory() {
  local uname_s uname_r arch os_desc raw_caption raw_version
  local ram_desc="" ram_mib="" ram_bytes mem_kb
  local docker_present=0 docker_version_out="" docker_daemon="unavailable"
  local docker_ram="" docker_mem_bytes container_runtime
  local ram_visible_docker disk_info virt_info flags cpu_virt
  local virt_raw commit status_porcelain repo_state changed_count
  local tool tool_line="" ver blockers="" os_is_windows=0 os_is_wsl=0

  uname_s="$(uname -s 2>/dev/null || printf 'unknown')"
  uname_r="$(uname -r 2>/dev/null || printf 'unknown')"
  arch="$(uname -m 2>/dev/null || printf 'unknown')"
  UNAME_S="$uname_s"
  if is_windows_bash; then os_is_windows=1; fi
  if is_wsl; then os_is_wsl=1; fi

  if [ "$os_is_windows" -eq 1 ]; then
    raw_caption="$(win_ps '[string](Get-CimInstance Win32_OperatingSystem).Caption' || true)"
    raw_version="$(win_ps '[string](Get-CimInstance Win32_OperatingSystem).Version' || true)"
    if [ -n "$raw_caption" ]; then
      os_desc="$raw_caption${raw_version:+ $raw_version} (Git Bash/MSYS2 on Windows; not native Linux or WSL2)"
    else
      os_desc="Windows (Git Bash/MSYS2; not native Linux or WSL2)"
    fi
  elif [ "$os_is_wsl" -eq 1 ]; then
    os_desc="$(read_os_pretty) (WSL2)"
  else
    os_desc="$(read_os_pretty)"
  fi

  if [ -r /proc/meminfo ] && grep -q '^MemTotal:' /proc/meminfo 2>/dev/null; then
    mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo)"
    ram_desc="$(awk -v kb="$mem_kb" 'BEGIN {printf "%.2f GiB (%.0f MiB) total (OS-visible)", kb / 1048576, kb / 1024}')"
    ram_mib="$(awk -v kb="$mem_kb" 'BEGIN {printf "%.0f", kb / 1024}')"
  elif [ "$os_is_windows" -eq 1 ]; then
    ram_bytes="$(win_ps '[string](Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory' || true)"
    case "$ram_bytes" in
      ''|*[!0-9]*) ;;
      *)
        ram_desc="$(awk -v b="$ram_bytes" 'BEGIN {printf "%.2f GiB (%.0f MiB) total (Windows physical host RAM)", b / 1073741824, b / 1048576}')"
        ram_mib="$(awk -v b="$ram_bytes" 'BEGIN {printf "%.0f", b / 1048576}')"
        ;;
    esac
  fi
  [ -n "$ram_desc" ] || ram_desc="unknown"

  if command -v docker >/dev/null 2>&1; then
    docker_present=1
    docker_version_out="$(docker --version 2>/dev/null | tr -d '\r' || true)"
    if docker info >/dev/null 2>&1; then
      docker_daemon="accessible"
      docker_mem_bytes="$(docker info --format '{{.MemTotal}}' 2>/dev/null | tr -d '\r\n' || true)"
      case "$docker_mem_bytes" in
        ''|*[!0-9]*) ;;
        *)
          docker_ram="$(awk -v b="$docker_mem_bytes" 'BEGIN {printf "%.2f GiB (%.0f MiB)", b / 1073741824, b / 1048576}')"
          ;;
      esac
    fi
    container_runtime="${docker_version_out:-Docker CLI present (version unknown)}; daemon: $docker_daemon"
  else
    container_runtime="docker not found (Docker Engine/daemon unavailable)"
  fi

  if [ -n "$docker_ram" ]; then
    ram_visible_docker="$docker_ram"
  elif [ "$docker_present" -eq 0 ]; then
    ram_visible_docker="unavailable (Docker not installed)"
  elif [ "$docker_daemon" != "accessible" ]; then
    ram_visible_docker="unavailable (Docker daemon unreachable)"
  else
    ram_visible_docker="unknown (docker info did not report MemTotal)"
  fi

  disk_info="$(LC_ALL=C df -Pk "$REPO_ROOT" 2>/dev/null \
    | awk 'NR==2 {printf "%.2f GiB total, %.2f GiB available (repo filesystem)", $2 / 1048576, $4 / 1048576}' \
    || true)"
  [ -n "$disk_info" ] || disk_info="unknown"

  if [ "$os_is_wsl" -eq 1 ]; then
    virt_info="WSL2 Linux VM under the Windows hypervisor; RAM visible to Docker depends on WSL/Docker memory settings"
  elif [ "$os_is_windows" -eq 1 ]; then
    virt_raw="$(win_ps '$c = Get-CimInstance Win32_ComputerSystem; $p = Get-CimInstance Win32_Processor | Select-Object -First 1; "HypervisorPresent=$($c.HypervisorPresent);VirtualizationFirmwareEnabled=$($p.VirtualizationFirmwareEnabled);VMMonitorModeExtensions=$($p.VMMonitorModeExtensions);SLAT=$($p.SecondLevelAddressTranslationExtensions)"' || true)"
    if [ -n "$virt_raw" ]; then
      virt_info="Windows host: $virt_raw"
    else
      virt_info="Windows host: virtualization details unavailable"
    fi
  elif [ -r /proc/cpuinfo ]; then
    flags="$(awk '/^flags[[:space:]]*:/ {print; exit}' /proc/cpuinfo 2>/dev/null || true)"
    if printf '%s\n' "$flags" | grep -Eq '(^|[[:space:]])(vmx|svm)([[:space:]]|$)'; then
      cpu_virt="$(printf '%s\n' "$flags" | tr ' ' '\n' | grep -E '^(vmx|svm)$' | sort -u | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
      virt_info="CPU virtualization flag present ($cpu_virt)"
    else
      virt_info="no CPU virtualization flag (vmx/svm) detected in /proc/cpuinfo"
    fi
  else
    virt_info="unknown"
  fi

  for tool in git docker kubectl kind helm jq yq curl go kubeconform trivy; do
    if command -v "$tool" >/dev/null 2>&1; then
      ver="$(normalize_version "$(extract_version "$tool" || true)")"
      if [ -n "$ver" ]; then
        tool_line="$tool_line $tool=$ver"
      else
        tool_line="$tool_line $tool=present(version-unknown)"
      fi
    else
      tool_line="$tool_line $tool=missing"
    fi
  done
  tool_line="${tool_line# }"

  commit="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || printf 'unknown')"
  status_porcelain="$(git -C "$REPO_ROOT" status --porcelain 2>/dev/null || true)"
  if [ -z "$status_porcelain" ]; then
    repo_state="clean"
  else
    changed_count="$(printf '%s\n' "$status_porcelain" | awk 'END {print NR}')"
    repo_state="dirty ($changed_count changed/untracked path(s); capture may include in-progress step artifacts)"
  fi

  add_blocker() {
    if [ -n "$blockers" ]; then
      blockers="$blockers"$'\n'"$1"
    else
      blockers="$1"
    fi
  }

  if [ -n "$ram_mib" ] && [ "$ram_mib" -lt 4096 ] 2>/dev/null; then
    add_blocker "RAM below the 4 GiB constrained minimum (${ram_mib} MiB reported)"
  fi
  if [ "$os_is_windows" -eq 1 ]; then
    add_blocker "running in Git Bash/MSYS2 on Windows, not native Linux or WSL2; use WSL2 (or a Linux host) for cluster steps"
  fi
  if [ "$os_is_windows" -eq 0 ] && [ "$os_is_wsl" -eq 0 ] && [ -r /proc/cpuinfo ] \
    && ! printf '%s\n' "$flags" | grep -Eq '(^|[[:space:]])(vmx|svm)([[:space:]]|$)'; then
    add_blocker "no hardware virtualization flag (vmx/svm) detected on this Linux host"
  fi
  if [ "$docker_present" -eq 0 ]; then
    add_blocker "Docker Engine/daemon unavailable (docker command not found)"
  elif [ "$docker_daemon" != "accessible" ]; then
    add_blocker "Docker daemon is not reachable"
  fi

  printf '# InfraForge host inventory\n'
  printf 'Commit: %s\n' "$commit"
  printf 'Date (UTC): %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'Environment: %s; %s %s %s; bash %s\n' "$os_desc" "$uname_s" "$uname_r" "$arch" "${BASH_VERSION:-unknown}"
  printf 'OS: %s\n' "$os_desc"
  printf 'Kernel: %s\n' "$uname_r"
  printf 'Architecture: %s\n' "$arch"
  printf 'RAM: %s\n' "$ram_desc"
  printf 'RAM visible to Docker: %s\n' "$ram_visible_docker"
  printf 'Disk: %s\n' "$disk_info"
  printf 'Container runtime: %s\n' "$container_runtime"
  printf 'Virtualization: %s\n' "$virt_info"
  printf 'Tools: %s\n' "$tool_line"
  printf 'Repository state: %s\n' "$repo_state"
  if [ -n "$blockers" ]; then
    printf '%s\n' "$blockers" | awk '{print "Blocker: " $0}'
  else
    printf 'Blocker: none detected by inventory\n'
  fi
}

run_strict() {
  [ -f "$VERSIONS_FILE" ] || die "missing scripts/versions.env (created in Step 1.2); no versions are pinned yet"

  # shellcheck disable=SC1090
  . "$VERSIONS_FILE"

  local failures=0

  check_fail() {
    printf 'FAIL: %s\n' "$*" >&2
    failures=$((failures + 1))
  }

  check_tool() {
    local label="$1" cmd="$2" var="$3" actual expected
    if ! command -v "$cmd" >/dev/null 2>&1; then
      check_fail "$label: command '$cmd' not found"
      return 0
    fi
    expected="${!var:-}"
    if [ -z "$expected" ]; then
      check_fail "$label: $var is not set in scripts/versions.env"
      return 0
    fi
    actual="$(extract_version "$cmd" 2>/dev/null || true)"
    actual="$(normalize_version "$actual")"
    expected="$(normalize_version "$expected")"
    if [ -z "$actual" ]; then
      check_fail "$label: installed version could not be determined"
      return 0
    fi
    if [ "$actual" != "$expected" ]; then
      check_fail "$label: installed $actual != pinned $expected ($var)"
      return 0
    fi
    printf 'OK: %s %s\n' "$label" "$actual"
  }

  check_image_pin() {
    local var="$1"
    local image="${!var:-}"
    local digest
    case "$image" in
      '')
        check_fail "$var is not set in scripts/versions.env"
        ;;
      *:latest|*:latest@*)
        check_fail "$var must not use the latest tag"
        ;;
      *@sha256:*)
        digest="${image##*@sha256:}"
        if printf '%s' "$digest" | grep -Eq '^[0-9a-f]{64}$'; then
          printf 'OK: %s digest-pinned\n' "$var"
        else
          check_fail "$var must end with @sha256:<64 lowercase hex characters>"
        fi
        ;;
      *)
        check_fail "$var must be pinned by digest (@sha256:<64 hex characters>)"
        ;;
    esac
  }

  check_dockerfile_pin() {
    local var="$1"
    local expected="${!var:-}"
    local dockerfile="$REPO_ROOT/workloads/forge-api/Dockerfile"
    local actual
    if [ -z "$expected" ]; then
      return 0
    fi
    if [ ! -r "$dockerfile" ]; then
      check_fail "$var: cannot read workloads/forge-api/Dockerfile to verify its pin"
      return 0
    fi
    actual="$(sed -nE "s/^[[:space:]]*ARG[[:space:]]+${var}=([^[:space:]]+)[[:space:]]*$/\1/p" "$dockerfile" | sed -n '1p')"
    if [ "$actual" != "$expected" ]; then
      check_fail "$var: Dockerfile default does not match scripts/versions.env"
      return 0
    fi
    printf 'OK: %s matches Dockerfile default\n' "$var"
  }

  check_tool "git" git GIT_VERSION
  check_tool "Docker Engine" docker DOCKER_VERSION
  check_tool "kubectl" kubectl KUBECTL_VERSION
  check_tool "kind" kind KIND_VERSION
  check_tool "Helm" helm HELM_VERSION
  check_tool "jq" jq JQ_VERSION
  check_tool "yq" yq YQ_VERSION
  check_tool "curl" curl CURL_VERSION
  check_tool "Go" go GO_VERSION
  check_tool "kubeconform" kubeconform KUBECONFORM_VERSION
  check_tool "Trivy" trivy TRIVY_VERSION

  check_image_pin KIND_NODE_IMAGE
  check_image_pin BUSYBOX_IMAGE
  check_image_pin GO_BUILDER_IMAGE
  check_image_pin RUNTIME_BASE_IMAGE
  check_dockerfile_pin GO_BUILDER_IMAGE
  check_dockerfile_pin RUNTIME_BASE_IMAGE

  if command -v docker >/dev/null 2>&1; then
    if docker info >/dev/null 2>&1; then
      printf 'OK: Docker daemon reachable\n'
    else
      check_fail "Docker daemon is not reachable"
    fi
  fi

  if [ "$failures" -ne 0 ]; then
    printf 'verify_tools_strict=failed (%s failure(s))\n' "$failures"
    return 1
  fi
  printf 'verify_tools_strict=passed\n'
}

main() {
  if [ "$#" -gt 1 ]; then
    die "expected exactly one mode (--inventory or --strict)"
  fi
  case "${1:-}" in
    --inventory) run_inventory ;;
    --strict) run_strict ;;
    -h|--help) usage ;;
    '') usage >&2; exit 2 ;;
    *) printf 'ERROR: unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
}

main "$@"
