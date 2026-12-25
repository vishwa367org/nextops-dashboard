#!/usr/bin/env bash

set -Eeuo pipefail

ACR_NAME="acrnextopsgitflow"
ACR_LOGIN_SERVER="acrnextopsgitflow.azurecr.io"
IMAGE_REPO="nextops-dashboard"

CONTAINER_NAME="nextops-dashboard"
BACKUP_NAME="nextops-dashboard-previous"

HOST_PORT="80"
CONTAINER_PORT="8080"

IMAGE_REF="${1:?Image digest reference is required}"

# Accept only an exact digest from the intended repository.
if [[ ! "$IMAGE_REF" =~ ^acrnextopsgitflow\.azurecr\.io/nextops-dashboard@sha256:[a-f0-9]{64}$ ]]; then
    echo "ERROR: Invalid image digest reference"
    exit 1
fi

# Prevent simultaneous deployments on this VM.
exec 9>/var/lock/nextops-frontend-deploy.lock

if ! flock -n 9; then
    echo "ERROR: Another deployment is running"
    exit 1
fi

export AZURE_CORE_OUTPUT=none
export AZURE_CONFIG_DIR="$(mktemp -d)"
export DOCKER_CONFIG="$(mktemp -d)"

cleanup() {
    rm -rf -- "$AZURE_CONFIG_DIR" "$DOCKER_CONFIG"
}

trap cleanup EXIT

echo "=== NextOps Frontend Deployment ==="

command -v docker >/dev/null
command -v az >/dev/null
command -v curl >/dev/null

systemctl is-active --quiet docker

echo "Authenticating with VM Managed Identity"

az login --identity \
    --allow-no-subscriptions \
    --output none

az acr login --name "$ACR_NAME"

echo "Pulling exact Docker image"

docker pull "$IMAGE_REF"

wait_for_health() {
    local container="$1"

    for i in $(seq 1 45); do
        local status

        status="$(docker inspect \
            --format='{{.State.Health.Status}}' \
            "$container" 2>/dev/null || true)"

        if [[ "$status" == "healthy" ]] &&
           curl -fsS --max-time 5 \
               "http://127.0.0.1:${HOST_PORT}/healthz" >/dev/null &&
           curl -fsS --max-time 5 \
               "http://127.0.0.1:${HOST_PORT}/" >/dev/null; then
            return 0
        fi

        sleep 2
    done

    return 1
}

# Refuse to overwrite a previous rollback container.
if docker container inspect "$BACKUP_NAME" >/dev/null 2>&1; then
    echo "ERROR: Previous backup container still exists"
    echo "Review and archive the previous container before proceeding"
    exit 1
fi

HAD_PREVIOUS=false
NEW_CONTAINER_STARTED=false

rollback() {
    trap - ERR
    set +e

    echo "DEPLOYMENT_FAILED"

    if [[ "$NEW_CONTAINER_STARTED" == "true" ]]; then
        docker logs --tail 20 "$CONTAINER_NAME"
        docker rm -f "$CONTAINER_NAME"
    fi

    if [[ "$HAD_PREVIOUS" == "true" ]]; then
        docker rename "$BACKUP_NAME" "$CONTAINER_NAME"

        if docker start "$CONTAINER_NAME" &&
           wait_for_health "$CONTAINER_NAME"; then
            echo "ROLLBACK_SUCCESS"
        else
            echo "ROLLBACK_FAILED"
        fi
    else
        echo "NO_PREVIOUS_CONTAINER_AVAILABLE"
    fi

    exit 1
}

if docker container inspect "$CONTAINER_NAME" >/dev/null 2>&1; then
    OLD_IMAGE="$(docker inspect \
        --format='{{.Config.Image}}' \
        "$CONTAINER_NAME")"

    echo "Preserving previous container"

    if ! wait_for_health "$CONTAINER_NAME"; then
        echo "ERROR: Existing container is not healthy"
        exit 1
    fi

    docker rename "$CONTAINER_NAME" "$BACKUP_NAME"
    HAD_PREVIOUS=true
fi

trap rollback ERR

if [[ "$HAD_PREVIOUS" == "true" ]]; then
    docker stop "$BACKUP_NAME"
fi

echo "Starting new frontend container"

docker create \
    --name "$CONTAINER_NAME" \
    --restart unless-stopped \
    --security-opt=no-new-privileges:true \
    --cap-drop=ALL \
    --read-only \
    --tmpfs /tmp:rw,nosuid,nodev,size=64m \
    --memory=256m \
    --cpus=1 \
    -p "${HOST_PORT}:${CONTAINER_PORT}" \
    "$IMAGE_REF"

NEW_CONTAINER_STARTED=true

docker start "$CONTAINER_NAME"

echo "Validating frontend health"

if ! wait_for_health "$CONTAINER_NAME"; then
    rollback
fi

trap - ERR

if [[ "$HAD_PREVIOUS" == "true" ]]; then
    docker rm "$BACKUP_NAME"

    echo "Previous image reference retained:"
    echo "$OLD_IMAGE"
fi

echo "DEPLOYED_IMAGE=$IMAGE_REF"
echo "NEXTOPS_DEPLOYMENT_SUCCESS"
