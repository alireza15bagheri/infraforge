#!/usr/bin/env bash
# Verify forge-api runtime security settings in the local infraforge cluster.
#
# Checks the kind context, Deployment/Pod security contexts, digest-pinned
# image, OCI runtime enforcement (UID/GID, capabilities, read-only rootfs,
# noNewPrivileges, seccomp), and that no usable shell exists in the container.
# Non-destructive; exits non-zero on the first failed assertion.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

CONTEXT="kind-infraforge"
NAMESPACE="forge-dev"
DEPLOYMENT="forge-api"
EXPECTED_UID="65532"
EXPECTED_GID="65532"
API_WAIT_ATTEMPTS=90
ROLLOUT_TIMEOUT="180s"

usage() {
  cat <<'EOF'
Usage: scripts/verify-runtime-security.sh

Verifies the running forge-api workload in the local kind cluster:
  - current kubectl context is kind-infraforge and the API server /readyz is ok
  - Deployment and live Pod request non-root UID/GID 65532 and RuntimeDefault seccomp
  - container securityContext disables privilege escalation, drops ALL
    capabilities, adds none, and sets a read-only root filesystem
  - the image is digest-pinned and the running pod imageID contains that digest
  - the node containerd OCI runtime spec confirms UID/GID 65532, empty
    capabilities, noNewPrivileges, read-only rootfs, and seccomp defaultAction
  - probes for /bin/sh, /bin/bash, and /bin/ash fail because the shell
    executables are absent from the distroless image

The script waits for the cluster after a WSL/Docker restart and is non-destructive.
EOF
}

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
  '')
    ;;
  *)
    printf 'ERROR: unknown argument: %s\n' "$1" >&2
    usage >&2
    exit 2
    ;;
esac
if [ "$#" -gt 1 ]; then
  printf 'ERROR: expected no arguments\n' >&2
  usage >&2
  exit 2
fi

for cmd in kubectl jq docker grep; do
  command -v "$cmd" >/dev/null 2>&1 || fail "required command not found: $cmd"
done

current_context="$(kubectl config current-context 2>/dev/null || true)"
[ "$current_context" = "$CONTEXT" ] \
  || fail "current kubectl context is '${current_context:-none}', expected $CONTEXT"
echo "OK: current context is $CONTEXT"

api_ready=0
for _ in $(seq 1 "$API_WAIT_ATTEMPTS"); do
  api_status="$(kubectl --context "$CONTEXT" get --raw='/readyz' 2>/dev/null || true)"
  if [ "$api_status" = "ok" ]; then
    api_ready=1
    break
  fi
  sleep 2
done
if [ "$api_ready" -ne 1 ]; then
  fail "Kubernetes API server /readyz did not return ok within $((API_WAIT_ATTEMPTS * 2))s"
fi
echo "OK: API server /readyz=ok"

kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout status "deploy/$DEPLOYMENT" \
  --timeout="$ROLLOUT_TIMEOUT" >/dev/null \
  || fail "deployment $DEPLOYMENT did not finish rolling out"
kubectl --context "$CONTEXT" -n "$NAMESPACE" wait --for=condition=Ready \
  pod -l "app.kubernetes.io/name=$DEPLOYMENT" --timeout="$ROLLOUT_TIMEOUT" >/dev/null \
  || fail "pod for deployment $DEPLOYMENT did not become Ready"
echo "OK: deployment $DEPLOYMENT rolled out and pod Ready"

deploy_json="$(kubectl --context "$CONTEXT" -n "$NAMESPACE" get "deploy/$DEPLOYMENT" -o json)"

printf '%s' "$deploy_json" | jq -e \
  --arg uid "$EXPECTED_UID" --arg gid "$EXPECTED_GID" '
  .spec.template.spec.securityContext.runAsNonRoot == true and
  (.spec.template.spec.securityContext.runAsUser | tostring) == $uid and
  (.spec.template.spec.securityContext.runAsGroup | tostring) == $gid and
  .spec.template.spec.securityContext.seccompProfile.type == "RuntimeDefault"
' >/dev/null || fail "Deployment pod securityContext is not non-root UID/GID $EXPECTED_UID/$EXPECTED_GID + RuntimeDefault seccomp"
echo "OK: Deployment pod securityContext is non-root $EXPECTED_UID:$EXPECTED_GID with RuntimeDefault seccomp"

printf '%s' "$deploy_json" | jq -e '
  .spec.template.spec.containers[0].securityContext.allowPrivilegeEscalation == false and
  .spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem == true and
  ((.spec.template.spec.containers[0].securityContext.capabilities.drop // []) | index("ALL") != null) and
  ((.spec.template.spec.containers[0].securityContext.capabilities.add // []) | length == 0) and
  (.spec.template.spec.containers[0].securityContext.privileged // false) == false
' >/dev/null || fail "Deployment container securityContext does not enforce allowPrivilegeEscalation=false, readOnlyRootFilesystem=true, capabilities drop ALL, non-privileged"
echo "OK: Deployment container securityContext drops ALL capabilities, is non-privileged, and has a read-only rootfs"

deploy_image="$(printf '%s' "$deploy_json" | jq -r '.spec.template.spec.containers[0].image // ""')"
printf '%s' "$deploy_image" | grep -Eq '^forge-api@sha256:[0-9a-f]{64}$' \
  || fail "Deployment image is not pinned to forge-api@sha256:<64 hex>: ${deploy_image:-<empty>}"
digest="${deploy_image#forge-api@}"
echo "OK: Deployment image is digest-pinned ($deploy_image)"

pod_json="$(kubectl --context "$CONTEXT" -n "$NAMESPACE" get pods \
  -l "app.kubernetes.io/name=$DEPLOYMENT" -o json)"
printf '%s' "$pod_json" | jq -e --arg image "$deploy_image" '
  (.items | length) >= 1 and
  all(.items[];
    .status.phase == "Running" and
    .status.containerStatuses[0].ready == true and
    .spec.containers[0].image == $image)
' >/dev/null || fail "no Running/Ready pod found for $DEPLOYMENT with image $deploy_image"

printf '%s' "$pod_json" | jq -e '
  .items[0].spec.securityContext.runAsNonRoot == true and
  .items[0].spec.securityContext.runAsUser == 65532 and
  .items[0].spec.securityContext.runAsGroup == 65532 and
  .items[0].spec.securityContext.seccompProfile.type == "RuntimeDefault" and
  .items[0].spec.containers[0].securityContext.allowPrivilegeEscalation == false and
  .items[0].spec.containers[0].securityContext.readOnlyRootFilesystem == true and
  ((.items[0].spec.containers[0].securityContext.capabilities.drop // []) | index("ALL") != null) and
  ((.items[0].spec.containers[0].securityContext.capabilities.add // []) | length == 0) and
  (.items[0].spec.containers[0].securityContext.privileged // false) == false
' >/dev/null || fail "live pod spec security contexts do not match the hardened settings"
pod_name="$(printf '%s' "$pod_json" | jq -r '.items[0].metadata.name')"
node_name="$(printf '%s' "$pod_json" | jq -r '.items[0].spec.nodeName')"
image_id="$(printf '%s' "$pod_json" | jq -r '.items[0].status.containerStatuses[0].imageID // ""')"
case "$image_id" in
  *"$digest"*) ;;
  *) fail "running pod $pod_name imageID '$image_id' does not contain the deployed digest $digest" ;;
esac
echo "OK: live pod $pod_name on $node_name uses digest $digest (imageID=$image_id)"

container_id="$(printf '%s' "$pod_json" | jq -r '.items[0].status.containerStatuses[0].containerID // ""')"
case "$container_id" in
  containerd://*) container_id="${container_id#containerd://}" ;;
  *) fail "unexpected container runtime ID for pod $pod_name: ${container_id:-<empty>}" ;;
esac
printf '%s' "$container_id" | grep -Eq '^[0-9a-f]{64}$' \
  || fail "unexpected container ID for pod $pod_name: $container_id"

runtime_json="$(docker exec "$node_name" crictl inspect "$container_id" 2>/dev/null)" \
  || fail "failed to inspect container $container_id on node $node_name via crictl"
printf '%s' "$runtime_json" | jq -e \
  --arg uid "$EXPECTED_UID" --arg gid "$EXPECTED_GID" '
  .status.state == "CONTAINER_RUNNING" and
  (.info.runtimeSpec.process.user.uid | tostring) == $uid and
  (.info.runtimeSpec.process.user.gid | tostring) == $gid and
  .info.runtimeSpec.process.noNewPrivileges == true and
  ((.info.runtimeSpec.process.capabilities // {}) == {}) and
  .info.runtimeSpec.root.readonly == true and
  .info.runtimeSpec.linux.seccomp != null and
  .info.runtimeSpec.linux.seccomp.defaultAction == "SCMP_ACT_ERRNO"
' >/dev/null || fail "OCI runtime spec on node $node_name does not enforce UID/GID $EXPECTED_UID/$EXPECTED_GID, empty capabilities, noNewPrivileges, read-only rootfs, and seccomp defaultAction"
echo "OK: OCI runtime spec enforces UID/GID $EXPECTED_UID:$EXPECTED_GID, noNewPrivileges, empty capabilities, read-only rootfs, and seccomp defaultAction=SCMP_ACT_ERRNO"

for shell_path in /bin/sh /bin/bash /bin/ash; do
  shell_rc=0
  shell_out="$(kubectl --context "$CONTEXT" -n "$NAMESPACE" exec "deploy/$DEPLOYMENT" \
    -- "$shell_path" -c 'id' 2>&1)" || shell_rc=$?
  if [ "$shell_rc" -eq 0 ]; then
    fail "shell probe succeeded for $shell_path; expected a shell-free runtime image"
  fi
  printf '%s' "$shell_out" | grep -Eqi \
    'no such file or directory|executable file not found|not found' \
    || fail "shell probe for $shell_path failed for an unexpected reason (rc=$shell_rc): $shell_out"
  echo "OK: shell probe for $shell_path failed as expected (rc=$shell_rc; executable absent)"
done

echo "verify_runtime_security=passed"
