#!/usr/bin/env bash
set -Eeuo pipefail

# Fetch Claude subscription usage using the OAuth token stored by Claude Code.
# Plasma's QML runtime parses and reshapes the JSON, so no external JSON
# utility is required.

TIMEOUT_SECONDS=30
CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
CREDENTIALS="${CLAUDE_CREDENTIALS:-$CONFIG_DIR/.credentials.json}"

if ! command -v curl >/dev/null 2>&1; then
    echo "Error: curl is required to fetch Claude usage." >&2
    exit 1
fi

if [[ ! -r "$CREDENTIALS" ]]; then
    echo "Error: Claude credentials not found: '$CREDENTIALS'" >&2
    echo "Make sure Claude Code is logged in by running: claude" >&2
    exit 1
fi

creds=$(<"$CREDENTIALS")

string_field() {
    local pattern='"'"$1"'"[[:space:]]*:[[:space:]]*"([^"]*)"'
    if [[ "$creds" =~ $pattern ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
    fi
}

access_token=$(string_field accessToken)
if [[ -z "$access_token" ]]; then
    echo "Error: no OAuth access token in '$CREDENTIALS'." >&2
    echo "Make sure Claude Code is logged in with a subscription by running: claude" >&2
    exit 1
fi

expires_pattern='"expiresAt"[[:space:]]*:[[:space:]]*([0-9]+)'
if [[ "$creds" =~ $expires_pattern ]] && (( BASH_REMATCH[1] / 1000 < $(date +%s) )); then
    echo "Error: Claude access token has expired." >&2
    echo "Run claude once to refresh it." >&2
    exit 1
fi

# Pass the token on stdin so it doesn't show up in the process list.
if ! response=$(printf 'Authorization: Bearer %s\n' "$access_token" |
        curl -sS --fail-with-body -m "$TIMEOUT_SECONDS" \
            -H @- \
            -H 'anthropic-beta: oauth-2025-04-20' \
            -H 'Content-Type: application/json' \
            https://api.anthropic.com/api/oauth/usage 2>&1); then
    echo "Error: Claude usage request failed:" >&2
    echo "$response" >&2
    exit 1
fi

printf '{"subscription_type":"%s","rate_limit_tier":"%s","usage":%s}\n' \
    "$(string_field subscriptionType)" "$(string_field rateLimitTier)" "$response"
