import QtQuick

// Usage state of a single provider (Codex, Claude, or Antigravity). Each provider's script
// output is converted by `parser` into the same normalized shape:
//   primary_*/secondary_* (used_percent, window_minutes, resets_at as unix
//   seconds), plan_type, rate_limit_reached, and optional credits_balance,
//   extra_limits [{ name, used_percent, resets_at }] and extra_usage.
Item {
    id: provider
    visible: false

    property string key
    property string title
    property bool active: false
    property string command
    property var parser: null

    property var usageData: null
    property string errorString: ""
    property bool loading: false

    readonly property int primaryUsed: usageData ? Math.round(usageData.primary_used_percent ?? 0) : 0
    readonly property int secondaryUsed: usageData ? Math.round(usageData.secondary_used_percent ?? 0) : 0
    readonly property bool rateLimitReached: usageData ? (usageData.rate_limit_reached !== null && usageData.rate_limit_reached !== undefined) : false
    readonly property string planType: usageData ? (usageData.plan_type ?? "") : ""

    // 0 = normal, 1 = warning, 2 = limit reached; see root.severityColor().
    // Colors aren't resolved here: this item isn't part of the visual tree,
    // so Kirigami.Theme doesn't resolve to the Plasma theme colors.
    readonly property int severity: rateLimitReached ? 2 : primaryUsed >= 80 ? 1 : 0

    readonly property string gaugeText: {
        if (loading) return "…"
        if (errorString !== "") return "!!"
        if (!usageData) return "—"
        return primaryUsed + "%"
    }

    function handleResult(exitCode, stdout, stderr) {
        loading = false
        if (parseInt(exitCode) !== 0) {
            errorString = stderr.trim() || i18n("Failed to fetch %1 usage (exit code %2).", title, exitCode)
            usageData = null
            return
        }
        try {
            usageData = parser(JSON.parse(stdout))
            errorString = ""
        } catch (e) {
            errorString = (e instanceof SyntaxError || !e.message) ? i18n("Failed to parse %1 usage response.", title) : e.message
            usageData = null
        }
    }
}
