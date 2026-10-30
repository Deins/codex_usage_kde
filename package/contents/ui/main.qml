import QtQuick
import QtQuick.Layouts

import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    ProviderState {
        id: codex
        key: "codex"
        title: i18n("Codex")
        active: plasmoid.configuration.showCodex || !plasmoid.configuration.showClaude
        command: root.codexCommand
        parser: root.codexUsageFromResponse
        onActiveChanged: if (active) root.refreshProvider(codex)
    }

    ProviderState {
        id: claude
        key: "claude"
        title: i18n("Claude")
        active: plasmoid.configuration.showClaude
        command: root.claudeCommand
        parser: root.claudeUsageFromResponse
        onActiveChanged: if (active) root.refreshProvider(claude)
    }

    readonly property var providers: [codex, claude].filter(p => p.active)
    // Provider shown in the expanded view; switched by its tab bar.
    property string currentKey: providers[0].key
    readonly property var currentProvider: providers.find(p => p.key === currentKey) ?? providers[0]

    function severityColor(severity) {
        return severity === 2 ? Kirigami.Theme.negativeTextColor :
               severity === 1 ? Kirigami.Theme.neutralTextColor :
               Kirigami.Theme.highlightColor
    }

    function providerSummary(p) {
        if (p.errorString !== "") return i18n("%1: error", p.title)
        if (!p.usageData) return i18n("%1: —", p.title)
        return i18n("%1: %2% (weekly %3%)", p.title, p.primaryUsed, p.secondaryUsed)
    }

    Plasmoid.title: i18n("AI Usage")
    Plasmoid.icon: "view-statistics"
    toolTipMainText: providers.length === 1 ? providerSummary(providers[0]) : i18n("AI Usage")
    toolTipSubText: providers.length === 1
                    ? (providers[0].planType ? i18n("Plan: %1", providers[0].planType) : "")
                    : providers.map(providerSummary).join("\n")

    function scriptPath(name) {
        var url = Qt.resolvedUrl("../scripts/" + name)
        return url.toString().replace("file://", "")
    }

    readonly property string codexCommand: {
        var path = plasmoid.configuration.codexBinaryPath || ""
        var cmd = "bash " + scriptPath("codex_usage.bash")
        if (path) {
            cmd = "CODEX_BIN=" + shellQuote(path) + " " + cmd
        }
        return cmd
    }

    readonly property string claudeCommand: {
        var path = plasmoid.configuration.claudeCredentialsPath || ""
        var cmd = "bash " + scriptPath("claude_usage.bash")
        if (path) {
            cmd = "CLAUDE_CREDENTIALS=" + shellQuote(path) + " " + cmd
        }
        return cmd
    }

    function shellQuote(s) {
        return "'" + s.replace(/'/g, "'\\''") + "'"
    }

    function codexUsageFromResponse(response) {
        if (response.error) {
            throw new Error(response.error.message || i18n("Codex App Server returned an error."))
        }

        var limits = response.result && response.result.rateLimits
        if (!limits && response.result && response.result.rateLimitsByLimitId) {
            var limitIds = Object.keys(response.result.rateLimitsByLimitId)
            limits = limitIds.length > 0 ? response.result.rateLimitsByLimitId[limitIds[0]] : null
        }
        if (!limits) {
            throw new Error(i18n("No rate-limit information was returned."))
        }

        return {
            primary_used_percent: limits.primary ? limits.primary.usedPercent : 0,
            primary_window_minutes: limits.primary ? limits.primary.windowDurationMins : 0,
            primary_resets_at: limits.primary ? limits.primary.resetsAt : null,
            secondary_used_percent: limits.secondary ? limits.secondary.usedPercent : 0,
            secondary_window_minutes: limits.secondary ? limits.secondary.windowDurationMins : 0,
            secondary_resets_at: limits.secondary ? limits.secondary.resetsAt : null,
            plan_type: limits.planType || "",
            rate_limit_reached: limits.rateLimitReachedType,
            credits_balance: limits.credits ? limits.credits.balance : null,
            credits_unlimited: limits.credits ? limits.credits.unlimited : false
        }
    }

    function isoToUnix(iso) {
        if (!iso) return null
        // Drop the microseconds, which Date.parse doesn't accept.
        var ms = Date.parse(iso.replace(/\.\d+/, ""))
        return isNaN(ms) ? null : Math.floor(ms / 1000)
    }

    function claudeUsageFromResponse(response) {
        var usage = response.usage
        if (!usage) {
            throw new Error(i18n("No rate-limit information was returned."))
        }

        var windows = [
            { limit: usage.five_hour, minutes: 300 },
            { limit: usage.seven_day, minutes: 10080 }
        ].filter(w => w.limit)
        if (windows.length === 0) {
            throw new Error(i18n("No rate-limit information was returned."))
        }
        var primary = windows[0]
        var secondary = windows[1] ?? { limit: null, minutes: 0 }

        var reached = windows.some(w => w.limit.utilization >= 100 || w.limit.locked_reason)

        var scoped = [
            { key: "seven_day_opus", name: i18n("Weekly Opus") },
            { key: "seven_day_sonnet", name: i18n("Weekly Sonnet") }
        ]
        var extraLimits = scoped.filter(s => usage[s.key]).map(s => ({
            name: s.name,
            used_percent: Math.round(usage[s.key].utilization),
            resets_at: isoToUnix(usage[s.key].resets_at)
        }))

        var extra = usage.extra_usage
        var scale = extra ? Math.pow(10, extra.decimal_places ?? 2) : 1
        var tier = /(\d+x)$/.exec(response.rate_limit_tier || "")

        return {
            primary_used_percent: primary.limit.utilization,
            primary_window_minutes: primary.minutes,
            primary_resets_at: isoToUnix(primary.limit.resets_at),
            secondary_used_percent: secondary.limit ? secondary.limit.utilization : 0,
            secondary_window_minutes: secondary.minutes,
            secondary_resets_at: secondary.limit ? isoToUnix(secondary.limit.resets_at) : null,
            plan_type: (response.subscription_type || "") + (tier ? " " + tier[1] : ""),
            rate_limit_reached: reached ? "rate_limit_reached" : null,
            extra_limits: extraLimits,
            extra_usage: extra && extra.is_enabled ? {
                used: (extra.used_credits ?? 0) / scale,
                limit: extra.monthly_limit !== null ? extra.monthly_limit / scale : null,
                currency: extra.currency || ""
            } : null
        }
    }

    Plasma5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []

        onNewData: (sourceName, data) => {
            for (var p of [codex, claude]) {
                if (p.command === sourceName) {
                    p.handleResult(data["exit code"], data["stdout"], data["stderr"])
                }
            }
            disconnectSource(sourceName)
        }

        function exec(cmd) {
            if (cmd) connectSource(cmd)
        }
    }

    function refreshProvider(p) {
        p.loading = true
        executable.exec(p.command)
    }

    function refresh() {
        providers.forEach(refreshProvider)
    }

    Timer {
        id: refreshTimer
        interval: Math.max(30, plasmoid.configuration.refreshInterval) * 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    compactRepresentation: CompactRep {}
    fullRepresentation: FullRep {}
    preferredRepresentation: compactRepresentation

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Refresh Now")
            icon.name: "view-refresh"
            onTriggered: root.refresh()
        }
    ]
}
