import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

// Expanded usage view for a single provider (see ProviderState.qml).
Item {
    id: view

    required property var provider

    component UsageBar: RowLayout {
        property int percent: 0
        property color barColor
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing
        Item {
            Layout.fillWidth: true
            implicitHeight: 6
            Rectangle {
                id: track
                anchors.fill: parent
                radius: 3
                color: Kirigami.ColorUtils.linearInterpolation(
                           Kirigami.Theme.backgroundColor,
                           Kirigami.Theme.textColor,
                           0.1)
            }
            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: track.width * Math.min(1, percent / 100)
                radius: 3
                color: barColor
            }
        }
        PlasmaComponents.Label {
            text: percent + "%"
            color: barColor
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            font.bold: true
        }
    }

    function fmtTimeLeft(unixTs) {
        if (!unixTs) return "—"
        var now = Math.floor(Date.now() / 1000)
        var diff = unixTs - now
        if (diff <= 0) return i18n("now")
        var d = Math.floor(diff / 86400)
        var h = Math.floor((diff % 86400) / 3600)
        var m = Math.floor((diff % 3600) / 60)
        if (d > 0) return d + "d " + h + "h"
        if (h > 0) return h + "h " + m + "m"
        return Math.max(1, m) + "m"
    }

    function windowName(minutes) {
        if (minutes === 10080) return i18n("Weekly")
        if (minutes >= 60 && minutes % 60 === 0) return i18n("%1-hour", minutes / 60)
        return i18n("%1-minute", minutes)
    }

    function remainingPerDay() {
        if (!provider.usageData) return "—"
        var resetsAt = null
        var used = 0
        if (provider.usageData.secondary_window_minutes >= 1440) {
            resetsAt = provider.usageData.secondary_resets_at
            used = provider.secondaryUsed
        } else if (provider.usageData.primary_window_minutes >= 1440) {
            resetsAt = provider.usageData.primary_resets_at
            used = provider.primaryUsed
        }
        if (!resetsAt) return "—"
        var daysLeft = (resetsAt - Date.now() / 1000) / 86400
        if (daysLeft <= 0) return "—"
        return i18n("%1% / day", ((100 - used) / daysLeft).toFixed(1))
    }

    function fmtCredits(raw) {
        if (raw === null || raw === undefined || raw === "") return "—"
        var val = parseFloat(raw)
        if (isNaN(val)) return "—"
        var rate = parseFloat(provider.key === "antigravity" ? plasmoid.configuration.antigravityCreditRate
                                                             : plasmoid.configuration.creditRate) || 0
        if (provider.key === "antigravity" && rate <= 0) return val.toFixed(0)
        var converted = val * rate
        var sym = plasmoid.configuration.currencySymbol || "€"
        return i18n("%1  (~%2%3)", val.toFixed(0), sym, converted.toFixed(1))
    }

    function fmtExtraUsage(extra) {
        if (!extra) return "—"
        var used = extra.used.toFixed(2)
        if (extra.limit === null) return i18n("%1 %2", used, extra.currency)
        return i18n("%1 / %2 %3", used, extra.limit.toFixed(2), extra.currency)
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents.Label {
            Layout.fillWidth: true
            text: provider.errorString
            color: Kirigami.Theme.negativeTextColor
            visible: provider.errorString !== ""
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 120

            CircularGauge {
                id: primaryGauge
                anchors.centerIn: parent
                readonly property real gaugeSize: Math.min(parent.width, parent.height) - Kirigami.Units.gridUnit
                width: gaugeSize
                height: gaugeSize
                value: provider.primaryUsed / 100
                gaugeColor: root.severityColor(provider.severity)
                arcWidth: Kirigami.Units.largeSpacing
                trackColor: Kirigami.ColorUtils.linearInterpolation(
                                Kirigami.Theme.backgroundColor,
                                Kirigami.Theme.textColor,
                                0.1)

                Column {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -primaryGauge.height * 0.015
                    spacing: primaryGauge.height * 0.025

                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 0

                        PlasmaComponents.Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: provider.gaugeText
                            color: primaryGauge.gaugeColor
                            font.pixelSize: primaryGauge.height * 0.22
                            font.bold: true
                        }

                        PlasmaComponents.Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: provider.usageData
                                  ? i18n("%1 usage", (provider.usageData.primary_label || windowName(provider.usageData.primary_window_minutes)))
                                  : ""
                            color: Kirigami.Theme.disabledTextColor
                            font.pixelSize: primaryGauge.height * 0.06
                            visible: provider.usageData !== null
                        }
                    }

                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: provider.usageData !== null && provider.usageData.primary_window_minutes > 0
                        spacing: 0

                        PlasmaComponents.Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: remainingPerDay()
                            color: Kirigami.Theme.textColor
                            font.pixelSize: primaryGauge.height * 0.09
                            font.bold: true
                        }

                        PlasmaComponents.Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: i18n("Remaining allowance")
                            color: Kirigami.Theme.disabledTextColor
                            font.pixelSize: primaryGauge.height * 0.05
                        }
                    }
                }
            }
        }

        Repeater {
            model: provider.usageData ? provider.usageData.quota_groups || [] : []

            ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                PlasmaComponents.Label {
                    text: modelData.name
                    font.bold: true
                }
                Repeater {
                    model: modelData.buckets

                    ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 0

                        RowLayout {
                            Layout.fillWidth: true
                            PlasmaComponents.Label {
                                text: modelData.name
                                Layout.fillWidth: true
                                color: Kirigami.Theme.disabledTextColor
                            }
                            PlasmaComponents.Label {
                                text: i18n("%1% left", modelData.remaining_percent)
                                color: modelData.disabled ? Kirigami.Theme.disabledTextColor :
                                       root.severityColor(modelData.used_percent >= 100 ? 2 : modelData.used_percent >= 80 ? 1 : 0)
                            }
                        }
                        PlasmaComponents.Label {
                            Layout.fillWidth: true
                            text: modelData.disabled ? i18n("Inactive while weekly limit is exhausted") :
                                  modelData.resets_at ? i18n("Resets in: %1", fmtTimeLeft(modelData.resets_at)) : ""
                            visible: modelData.disabled || !!modelData.resets_at
                            wrapMode: Text.Wrap
                            color: Kirigami.Theme.disabledTextColor
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: provider.key === "antigravity" && provider.usageData !== null
                     && provider.usageData.credits_balance !== null
                     && provider.usageData.credits_balance !== undefined

            PlasmaComponents.Label {
                text: i18n("AI credits:")
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: provider.usageData ? fmtCredits(provider.usageData.credits_balance) : ""
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Kirigami.Units.smallSpacing
            rowSpacing: Math.round(Kirigami.Units.smallSpacing * 0.5)
            visible: provider.usageData !== null && provider.errorString === "" && !provider.usageData.quota_groups

            PlasmaComponents.Label {
                text: provider.usageData
                      ? i18n("%1 usage:", (provider.usageData.primary_label || windowName(provider.usageData.primary_window_minutes)))
                      : ""
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }
            UsageBar {
                percent: provider.primaryUsed
                barColor: root.severityColor(provider.severity)
            }

            PlasmaComponents.Label {
                text: provider.usageData
                      ? i18n("%1 usage:", windowName(provider.usageData.secondary_window_minutes))
                      : ""
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                visible: provider.usageData && provider.usageData.secondary_window_minutes > 0
            }
            UsageBar {
                visible: provider.usageData && provider.usageData.secondary_window_minutes > 0
                percent: provider.secondaryUsed
                barColor: Kirigami.Theme.positiveTextColor
            }

            PlasmaComponents.Label {
                text: provider.usageData
                      ? i18n("%1 resets in:", (provider.usageData.primary_label || windowName(provider.usageData.primary_window_minutes)))
                      : ""
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: provider.usageData ? fmtTimeLeft(provider.usageData.primary_resets_at) : ""
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }

            PlasmaComponents.Label {
                text: provider.usageData
                      ? i18n("%1 resets in:", windowName(provider.usageData.secondary_window_minutes))
                      : ""
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                visible: provider.usageData && provider.usageData.secondary_window_minutes > 0
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: provider.usageData ? fmtTimeLeft(provider.usageData.secondary_resets_at) : ""
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                visible: provider.usageData && provider.usageData.secondary_window_minutes > 0
            }

            PlasmaComponents.Label {
                text: i18n("Credits:")
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                visible: provider.key !== "antigravity" && provider.usageData && provider.usageData.credits_balance !== undefined
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: provider.usageData ? fmtCredits(provider.usageData.credits_balance) : ""
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                visible: provider.key !== "antigravity" && provider.usageData && provider.usageData.credits_balance !== undefined
            }

            Repeater {
                model: provider.usageData ? provider.usageData.extra_limits || [] : []

                ColumnLayout {
                    required property var modelData
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        PlasmaComponents.Label {
                            text: i18n("%1 usage:", modelData.name)
                            color: Kirigami.Theme.disabledTextColor
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                        }
                        UsageBar {
                            percent: modelData.used_percent
                            barColor: Kirigami.Theme.positiveTextColor
                        }
                    }
                    PlasmaComponents.Label {
                        visible: !!modelData.resets_at
                        text: i18n("Resets in: %1", fmtTimeLeft(modelData.resets_at))
                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                        color: Kirigami.Theme.disabledTextColor
                    }
                }
            }

            PlasmaComponents.Label {
                text: i18n("Extra usage:")
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                visible: !!(provider.usageData && provider.usageData.extra_usage)
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: provider.usageData ? fmtExtraUsage(provider.usageData.extra_usage) : ""
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                visible: !!(provider.usageData && provider.usageData.extra_usage)
            }

            PlasmaComponents.Label {
                text: i18n("Plan:")
                color: Kirigami.Theme.disabledTextColor
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: provider.planType
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                font.capitalization: Font.Capitalize
            }
        }
    }
}
