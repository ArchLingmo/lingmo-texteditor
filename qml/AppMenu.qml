/*
 * Copyright (C) 2026 Lingmo OS Team.
 */

import QtQuick
import QtQuick.Controls

// LingmoStyle's Menu, as wide as its widest entry (the style keeps it at its
// background's 200 px, which cuts longer labels and shortcuts)
Menu {
    id: menu

    implicitWidth: {
        let widest = 200
        for (let i = 0; i < menu.count; ++i) {
            const item = menu.itemAt(i)
            if (item && item.visible)
                widest = Math.max(widest, item.implicitWidth + menu.leftPadding + menu.rightPadding)
        }
        return widest
    }
}
