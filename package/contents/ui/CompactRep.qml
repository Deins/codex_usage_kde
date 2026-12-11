import QtQuick
import QtQuick.Layouts

import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

Item {
    id: compactRoot

    readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    // Show one gauge per enabled provider, or nest them in provider order.
    readonly property bool nested: plasmoid.configuration.compactLayout === 1
    readonly property int gaugeCount: nested ? 1 : root.providers.length
    readonly property real side: vertical ? width : height

    // Match the KDE CPU monitor's square pie-chart face in a panel.
    Layout.fillHeight: !vertical
    Layout.fillWidth: vertical
    Layout.preferredWidth: vertical ? -1 : side * gaugeCount + spacing * (gaugeCount - 1)
    Layout.minimumWidth: Layout.preferredWidth
    Layout.maximumWidth: Layout.preferredWidth
    Layout.preferredHeight: vertical ? side * gaugeCount + spacing * (gaugeCount - 1) : -1
    Layout.minimumHeight: Layout.preferredHeight
    Layout.maximumHeight: Layout.preferredHeight

    readonly property real spacing: Kirigami.Units.smallSpacing
    readonly property color trackColor: Kirigami.ColorUtils.linearInterpolation(
                                            Kirigami.Theme.backgroundColor,
                                            Kirigami.Theme.textColor,
                                            0.1)

    function toggle(provider) {
        if (root.expanded && root.currentProvider === provider) {
            root.expanded = false
        } else {
            root.currentKey = provider.key
            root.expanded = true
        }
    }

    Grid {
        anchors.fill: parent
        visible: !compactRoot.nested
        columns: compactRoot.vertical ? 1 : compactRoot.gaugeCount
        spacing: compactRoot.spacing

        Repeater {
            model: compactRoot.nested ? [] : root.providers

            Item {
                id: cell
                required property var modelData
                width: compactRoot.side
                height: compactRoot.side

                CircularGauge {
                    anchors.fill: parent
                    value: cell.modelData.primaryUsed / 100
                    gaugeColor: root.severityColor(cell.modelData.severity)
                    // These are the values used by KDE's CPU pie-chart face.
                    arcWidth: Kirigami.Units.smallSpacing
                    trackColor: compactRoot.trackColor
                }

                PlasmaComponents.Label {
                    anchors.centerIn: parent
                    text: cell.modelData.gaugeText
                    color: Kirigami.Theme.textColor
                    font: Kirigami.Theme.defaultFont
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPointSize: Kirigami.Theme.smallFont.pointSize * 0.8
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: compactRoot.toggle(cell.modelData)
                }
            }
        }
    }

    Item {
        id: nestedFace
        anchors.fill: parent
        visible: compactRoot.nested

        readonly property real arcWidth: Math.min(Kirigami.Units.smallSpacing, compactRoot.side / (root.providers.length * 4 + 2))
        // The most constrained provider is shown in the center.
        readonly property var busiest: root.providers.reduce(
            (a, b) => (b.usageData && (!a.usageData || b.primaryUsed > a.primaryUsed)) ? b : a)

        Repeater {
            model: compactRoot.nested ? root.providers : []

            CircularGauge {
                required property var modelData
                required property int index
                anchors.centerIn: parent
                width: Math.max(nestedFace.arcWidth * 2, compactRoot.side - index * (nestedFace.arcWidth + 1) * 2)
                height: width
                value: modelData.primaryUsed / 100
                gaugeColor: root.severityColor(modelData.severity)
                arcWidth: nestedFace.arcWidth
                trackColor: compactRoot.trackColor
            }
        }

        PlasmaComponents.Label {
            anchors.centerIn: parent
            width: Math.max(1, compactRoot.side - root.providers.length * (nestedFace.arcWidth + 1) * 2)
            text: nestedFace.busiest.gaugeText
            color: Kirigami.Theme.textColor
            font: Kirigami.Theme.defaultFont
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            fontSizeMode: Text.HorizontalFit
            minimumPointSize: Kirigami.Theme.smallFont.pointSize * 0.8
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.expanded = !root.expanded
        }
    }
}
