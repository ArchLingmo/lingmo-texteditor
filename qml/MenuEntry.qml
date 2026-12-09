/*
 * Copyright (C) 2026 Lingmo OS Team.
 */

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import LingmoUI.CompatibleModule 3.0 as LingmoUI

// Menu item with its keyboard shortcut on the right
MenuItem {
    id: control

    property string shortcut: ""
    // LingmoStyle's MenuItem has "ink" (white on the highlight); other styles don't
    readonly property color labelColor: control.ink !== undefined ? control.ink
                                        : (enabled ? LingmoUI.Theme.textColor : LingmoUI.Theme.disabledTextColor)

    // Wide enough for the label, the check mark and the shortcut
    implicitWidth: Math.max(180, leftPadding + rightPadding + _label.implicitWidth + _label.Layout.leftMargin
                                 + (shortcut !== "" ? _shortcut.implicitWidth + _row.spacing : 0)
                                 + LingmoUI.Units.smallSpacing)

    contentItem: RowLayout {
        id: _row
        spacing: LingmoUI.Units.largeSpacing * 2

        Label {
            id: _label
            Layout.fillWidth: true
            Layout.minimumWidth: implicitWidth
            Layout.leftMargin: control.checkable && control.indicator ? control.indicator.width + control.spacing : 0
            text: control.text
            font: control.font
            color: control.labelColor
        }

        Label {
            id: _shortcut
            visible: control.shortcut !== ""
            text: control.shortcut
            font: control.font
            color: control.labelColor
            opacity: 0.6
        }
    }
}
