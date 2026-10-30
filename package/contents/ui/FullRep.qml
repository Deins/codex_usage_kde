import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

Item {
    id: full

    Layout.preferredWidth: 300
    Layout.preferredHeight: 380 + (tabs.visible ? tabs.implicitHeight : 0)
    Layout.minimumWidth: 250
    Layout.minimumHeight: 300

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.largeSpacing

        PlasmaComponents.TabBar {
            id: tabs
            Layout.fillWidth: true
            visible: root.providers.length > 1
            currentIndex: root.providers.indexOf(root.currentProvider)

            Repeater {
                model: root.providers

                PlasmaComponents.TabButton {
                    required property var modelData
                    text: modelData.errorString !== "" ? i18n("%1 (!)", modelData.title) : modelData.title
                    onClicked: root.currentKey = modelData.key
                }
            }
        }

        ProviderView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            provider: root.currentProvider
        }
    }
}
