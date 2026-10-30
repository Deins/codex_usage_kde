#!/usr/bin/env bash
# Mock version of claude_usage.bash for testing without Claude Code installed.
set -Eeuo pipefail

cat <<'JSON'
{
    "subscription_type": "max",
    "rate_limit_tier": "default_claude_max_5x",
    "usage": {
        "five_hour": { "utilization": 71.0, "resets_at": "2026-10-30T23:39:59.982909+00:00" },
        "seven_day": { "utilization": 29.0, "resets_at": "2026-11-05T11:59:59.982929+00:00" },
        "seven_day_opus": null,
        "seven_day_sonnet": { "utilization": 12.0, "resets_at": "2026-11-05T11:59:59.982929+00:00" },
        "extra_usage": {
            "is_enabled": true,
            "monthly_limit": 1500,
            "used_credits": 230.0,
            "currency": "EUR",
            "decimal_places": 2
        }
    }
}
JSON
