#!/usr/bin/env bash
# Provision infra for one app + environment, then build and roll out its images.
# Used by both GitHub Actions and Azure DevOps (expects an `az` session that is already logged in).
#
# usage: scripts/deploy.sh <app-dir> <environment> <location> <image-tag> [--what-if]
#   app-dir      e.g. apps/sample-web  (holds <environment>.bicepparam, frontend/, backend/)
#   environment  dev | test | prod
# env vars:
#   RESOURCE_GROUP  override the default rg-<app>-<environment>
set -euo pipefail

APP_DIR=${1:?app-dir}; ENVIRONMENT=${2:?environment}; LOCATION=${3:?location}; TAG=${4:?image-tag}
WHAT_IF=${5:-}
APP=$(basename "$APP_DIR")
RG=${RESOURCE_GROUP:-rg-$APP-$ENVIRONMENT}
PARAMS="$APP_DIR/$ENVIRONMENT.bicepparam"
PLACEHOLDER="mcr.microsoft.com/k8se/quickstart:latest"

[[ -f "$PARAMS" ]] || { echo "No parameter file $PARAMS"; exit 1; }
echo "App=$APP Env=$ENVIRONMENT RG=$RG Params=$PARAMS Tag=$TAG"

az group create -n "$RG" -l "$LOCATION" --tags app="$APP" environment="$ENVIRONMENT" -o none

# Images currently running (convention: one resource group per app per environment),
# so re-provisioning never rolls an app back to the placeholder image.
current_image() {
  local img
  img=$(az containerapp list -g "$RG" --query "[?contains(name,'-$1-')].properties.template.containers[0].image | [0]" -o tsv 2>/dev/null || true)
  [[ "$img" == "$PLACEHOLDER" ]] && img=""
  echo "$img"
}
FE_IMAGE=$(current_image web)
BE_IMAGE=$(current_image api)
# Read by readEnvironmentVariable() in the .bicepparam files
export FRONTEND_IMAGE="$FE_IMAGE" BACKEND_IMAGE="$BE_IMAGE"

if [[ "$WHAT_IF" == "--what-if" ]]; then
  az deployment group what-if -g "$RG" -p "$PARAMS"
  exit 0
fi

echo "::group::Provision infrastructure"
OUT=$(az deployment group create -g "$RG" -n "$APP-$ENVIRONMENT-$(date +%Y%m%d%H%M%S)" \
  -p "$PARAMS" --query properties.outputs -o json)
echo "::endgroup::"
o() { echo "$OUT" | jq -r ".$1.value"; }

ACR=$(o acrName); LOGIN=$(o acrLoginServer)

# Build in ACR (no Docker daemon needed on the agent) and roll out a new revision.
roll_out() { # <component-dir> <image-name> <container-app> <target-port>
  local dir=$1 name=$2 app=$3 port=$4
  if [[ -z "$app" ]]; then echo "Skip $name: component not enabled"; return; fi
  if [[ ! -f "$dir/Dockerfile" ]]; then echo "Skip $name: no $dir/Dockerfile (placeholder image stays)"; return; fi
  echo "::group::Build and deploy $name"
  az acr build -r "$ACR" -t "$APP/$name:$TAG" "$dir" -o none
  az containerapp update -g "$RG" -n "$app" --image "$LOGIN/$APP/$name:$TAG" -o none
  local current_port
  current_port=$(az containerapp show -g "$RG" -n "$app" --query properties.configuration.ingress.targetPort -o tsv)
  [[ "$current_port" != "$port" ]] && az containerapp ingress update -g "$RG" -n "$app" --target-port "$port" -o none
  echo "::endgroup::"
}
roll_out "$APP_DIR/backend"  api "$(o backendAppName)"  "$(o backendTargetPort)"
roll_out "$APP_DIR/frontend" web "$(o frontendAppName)" "$(o frontendTargetPort)"

echo "Frontend:  $(o frontendUrl)"
[[ -n "$(o apimApiUrl)" ]] && echo "APIM API:  $(o apimApiUrl)"
[[ -n "$(o foundryProjectEndpoint)" ]] && echo "Foundry:   $(o foundryProjectEndpoint)"
exit 0
