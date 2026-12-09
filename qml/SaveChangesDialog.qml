/*
 * Copyright (C) 2026 Lingmo OS Team.
 */

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import LingmoUI.CompatibleModule 3.0 as LingmoUI

// "Save changes?" before a modified document is closed. ask() calls back with
// "save", "discard" or "cancel".
Popup {
    id: dialog

    property string fileName: ""
    property var callback: null

    modal: true
    anchors.centerIn: Overlay.overlay
    width: Math.min(440, parent ? parent.width - LingmoUI.Units.largeSpacing * 4 : 440)
    closePolicy: Popup.CloseOnEscape

    function ask(name, cb) {
        fileName = name
        callback = cb
        open()
        _saveButton.forceActiveFocus()
    }

    function finish(choice) {
        const cb = callback
        callback = null
        close()
        if (cb)
            cb(choice)
    }

    // Escape, or closed any other way: same as Cancel
    onClosed: if (callback) finish("cancel")

    contentItem: ColumnLayout {
        spacing: LingmoUI.Units.largeSpacing

        Keys.onReturnPressed: dialog.finish("save")
        Keys.onEnterPressed: dialog.finish("save")

        Label {
            Layout.fillWidth: true
            text: qsTr("Save changes to “%1” before closing?").arg(dialog.fileName)
            color: LingmoUI.Theme.textColor
            font.pointSize: LingmoUI.Units.fontHeading
            font.weight: Font.DemiBold
            wrapMode: Text.Wrap
        }

        Label {
            Layout.fillWidth: true
            text: qsTr("If you don't save, your changes will be lost.")
            color: LingmoUI.Theme.secondaryTextColor
            font.pointSize: LingmoUI.Units.fontBody
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: LingmoUI.Units.smallSpacing
            spacing: LingmoUI.Units.smallSpacing

            LingmoUI.ActionButton {
                text: qsTr("Discard")
                destructive: true
                subtle: true
                onClicked: dialog.finish("discard")
            }

            Item { Layout.fillWidth: true }

            LingmoUI.ActionButton {
                text: qsTr("Cancel")
                onClicked: dialog.finish("cancel")
            }

            LingmoUI.ActionButton {
                id: _saveButton
                text: qsTr("Save")
                primary: true
                onClicked: dialog.finish("save")
            }
        }
    }
}
