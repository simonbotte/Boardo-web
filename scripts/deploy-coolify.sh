#!/usr/bin/env bash
# GitHub runner: ask Coolify to deploy exactly the main commit whose image build passed.
set -euo pipefail

fail() { printf '%s\n' "$1" >&2; exit 1; }
for key in COOLIFY_URL COOLIFY_APP_UUID COOLIFY_TOKEN DEPLOY_HEALTH_URL GITHUB_SHA GITHUB_REPOSITORY GITHUB_TOKEN; do
    [[ -n "${!key:-}" ]] || fail "Missing deployment setting: $key"
done
[[ "$COOLIFY_URL" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] || fail 'Use the HTTPS Coolify URL without a trailing slash.'
[[ "$COOLIFY_APP_UUID" =~ ^[A-Za-z0-9]+$ ]] || fail 'Invalid Coolify application UUID.'
[[ "$DEPLOY_HEALTH_URL" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._/-]*)?$ ]] || fail 'Use a public HTTPS URL of the site.'
[[ "$GITHUB_SHA" =~ ^[a-f0-9]{40}$ ]] || fail 'Invalid commit SHA.'
command -v jq > /dev/null || fail 'Missing jq.'

# A run that finishes after a newer push must not roll production back.
head=$(curl --fail --silent --show-error --max-time 30 -H "Authorization: Bearer $GITHUB_TOKEN" \
    -H 'Accept: application/vnd.github+json' "https://api.github.com/repos/$GITHUB_REPOSITORY/commits/main" | jq -r '.sha')
if [[ "$head" != "$GITHUB_SHA" ]]; then
    printf 'Skipped: main now points to %s, which deploys separately.\n' "$head"
    exit 0
fi

coolify() {
    local response
    if ! response=$(curl --fail-with-body --silent --show-error --connect-timeout 10 --max-time 60 \
        -H "Authorization: Bearer $COOLIFY_TOKEN" -H 'Accept: application/json' "$@"); then
        printf 'Coolify API error: %s\n' "$(jq -r '.message // empty' <<< "$response" 2> /dev/null)" >&2
        return 1
    fi
    printf '%s' "$response"
}

# Pin the built commit, then queue the deployment (Coolify auto-deploy stays disabled).
coolify -X PATCH -H 'Content-Type: application/json' --data "{\"git_commit_sha\":\"$GITHUB_SHA\"}" \
    "$COOLIFY_URL/api/v1/applications/$COOLIFY_APP_UUID" > /dev/null
# Coolify 4.7+ only accepts POST on /deploy.
deployment=$(coolify -X POST "$COOLIFY_URL/api/v1/deploy?uuid=$COOLIFY_APP_UUID&force=false" | jq -r '.deployments[0].deployment_uuid // empty')
[[ "$deployment" =~ ^[A-Za-z0-9-]+$ ]] || fail 'Coolify did not queue a deployment.'
printf 'Coolify deployment %s for %s\n' "$deployment" "$GITHUB_SHA"

status=''
for _ in $(seq 1 120); do
    status=$(coolify "$COOLIFY_URL/api/v1/deployments/$deployment" | jq -r '.status // empty')
    case "$status" in
        finished) break ;;
        failed|cancelled*) fail "Coolify deployment $status: see its logs in Coolify." ;;
    esac
    sleep 10
done
[[ "$status" == finished ]] || fail "Coolify deployment still '$status' after 20 minutes."

curl --fail --silent --show-error --retry 12 --retry-delay 5 --retry-all-errors \
    --connect-timeout 5 --max-time 10 "$DEPLOY_HEALTH_URL" > /dev/null
printf 'Deployed commit %s\n' "$GITHUB_SHA"
