import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls

import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.components as PlasmaComponents

KCM.SimpleKCM {
    property alias cfg_refreshInterval: intervalSpin.value
    property alias cfg_showCodex: codexCheck.checked
    property alias cfg_showAntigravity: antigravityCheck.checked
    property alias cfg_showClaude: claudeCheck.checked
    property alias cfg_compactLayout: layoutCombo.currentIndex
    property alias cfg_codexBinaryPath: codexPathField.text
    property alias cfg_claudeCredentialsPath: claudeCredentialsField.text
    property alias cfg_antigravityPrimarySource: antigravitySourceCombo.currentIndex
    property alias cfg_antigravityBinaryPath: antigravityBinaryField.text
    property alias cfg_antigravityPort: antigravityPortField.value
    property alias cfg_antigravityTokenPath: antigravityTokenField.text
    property alias cfg_creditRate: creditRateField.text
    property alias cfg_antigravityCreditRate: antigravityCreditRateField.text
    property alias cfg_currencySymbol: currencyField.text

    Kirigami.FormLayout {
        PlasmaComponents.SpinBox {
            id: intervalSpin
            from: 120
            to: 3600
            stepSize: 60
            Kirigami.FormData.label: i18n("Refresh interval (seconds):")
        }

        Controls.CheckBox {
            id: codexCheck
            Kirigami.FormData.label: i18n("Show:")
            text: i18n("Codex")
            // At least one provider has to stay enabled.
            enabled: claudeCheck.checked || antigravityCheck.checked
        }

        Controls.CheckBox {
            id: claudeCheck
            text: i18n("Claude")
            enabled: codexCheck.checked || antigravityCheck.checked
        }

        Controls.CheckBox {
            id: antigravityCheck
            text: i18n("Antigravity")
            enabled: codexCheck.checked || claudeCheck.checked
        }

        Controls.ComboBox {
            id: layoutCombo
            Kirigami.FormData.label: i18n("Panel icon:")
            enabled: Number(codexCheck.checked) + Number(claudeCheck.checked) + Number(antigravityCheck.checked) > 1
            model: [i18n("Side by side"), i18n("Nested rings")]
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: ""
            text: i18n("How the panel icon shows enabled providers. Nested rings run from outer to inner in this order: Codex, Claude, Antigravity. The center shows the highest usage.")
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Kirigami.Separator {
            Kirigami.FormData.label: ""
            Kirigami.FormData.isSection: true
        }

        PlasmaComponents.TextField {
            id: codexPathField
            Kirigami.FormData.label: i18n("Codex binary path:")
            placeholderText: i18n("auto-detect (leave empty)")
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: ""
            text: i18n("Full path to the codex executable. Leave empty to auto-detect from PATH.")
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        PlasmaComponents.TextField {
            id: claudeCredentialsField
            Kirigami.FormData.label: i18n("Claude credentials:")
            placeholderText: i18n("~/.claude/.credentials.json")
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: ""
            text: i18n("Claude Code's OAuth credentials file. Leave empty to use the default location.")
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: i18n("Antigravity:")
            text: i18n("Detected automatically from a running Antigravity daemon (~/.gemini/antigravity/daemon) or by running the Antigravity CLI (including Zed's antigravity-acp binary).")
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Controls.ComboBox {
            id: antigravitySourceCombo
            Kirigami.FormData.label: i18n("Antigravity main gauge:")
            model: [
                i18n("All groups (highest usage)"),
                i18n("Gemini models"),
                i18n("Claude & GPT models")
            ]
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: ""
            text: i18n("Which Antigravity quota group drives the panel and popup gauge. All groups are still listed in the popup.")
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Controls.CheckBox {
            id: manualAntigravityCheck
            text: i18n("Override Antigravity connection (advanced)")
            checked: antigravityBinaryField.text !== "" || antigravityPortField.value !== 0 || antigravityTokenField.text !== ""
            onToggled: {
                if (!checked) {
                    antigravityBinaryField.text = ""
                    antigravityPortField.value = 0
                    antigravityTokenField.text = ""
                }
            }
        }

        PlasmaComponents.TextField {
            id: antigravityBinaryField
            visible: manualAntigravityCheck.checked
            Kirigami.FormData.label: i18n("Antigravity CLI path:")
            placeholderText: i18n("auto-detect (leave empty)")
        }

        PlasmaComponents.SpinBox {
            id: antigravityPortField
            visible: manualAntigravityCheck.checked
            Kirigami.FormData.label: i18n("Antigravity server port:")
            from: 0
            to: 65535
        }

        PlasmaComponents.TextField {
            id: antigravityTokenField
            visible: manualAntigravityCheck.checked
            Kirigami.FormData.label: i18n("Antigravity CSRF token file:")
            placeholderText: i18n("auto-detect (leave empty)")
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: ""
            visible: manualAntigravityCheck.checked
            text: i18n("Leave all fields empty / 0 for automatic detection. Set the CLI path to override the antigravity/agy executable used for fallback queries, or set port and token file to connect manually to a local language server.")
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Kirigami.Separator {
            Kirigami.FormData.label: ""
            Kirigami.FormData.isSection: true
        }

        PlasmaComponents.TextField {
            id: creditRateField
            Kirigami.FormData.label: i18n("Codex credit rate:")
            placeholderText: "0.04"
            validator: DoubleValidator { bottom: 0; top: 1000; decimals: 4; notation: DoubleValidator.StandardNotation }
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: ""
            text: i18n("Conversion rate: 1 credit = N in your currency. Default: 0.04 (500 credits ≈ €20).")
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        PlasmaComponents.TextField {
            id: antigravityCreditRateField
            Kirigami.FormData.label: i18n("Antigravity credit rate:")
            placeholderText: "0.011196"
            validator: DoubleValidator { bottom: 0; top: 1000; decimals: 6; notation: DoubleValidator.StandardNotation }
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: ""
            text: i18n("Value of 1 Antigravity AI credit in your currency. Enter your purchase price divided by the number of credits. Default: 0.011196 (2,500 credits = €27.99). Set to 0 to show credits without a money estimate. Uses the currency symbol below.")
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        PlasmaComponents.TextField {
            id: currencyField
            Kirigami.FormData.label: i18n("Currency symbol:")
            placeholderText: "€"
        }
    }
}
