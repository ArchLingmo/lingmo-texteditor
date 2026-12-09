/*
 * Copyright (C) 2023 - 2026 LingmoOS Team.
 */

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import LingmoUI.CompatibleModule 3.0 as LingmoUI
import Lingmo.TextEditor 1.0

// One document (one tab): line numbers, the text, and the banners for disk
// changes and save errors.
Item {
    id: control

    // App settings (wrap, font size, line numbers...), from main.qml
    property QtObject settings
    // Shown while the document has no file
    property string untitledName: ""
    // Last save error; shown in a banner until dismissed
    property string errorText: ""

    readonly property alias handler: _doc
    readonly property alias textArea: body
    readonly property string filePath: _doc.filePath
    readonly property string displayName: _doc.fileName !== "" ? _doc.fileName : untitledName
    readonly property bool modified: _doc.modified
    // Read by the tab bar
    readonly property string tabName: displayName + (modified ? " *" : "")

    signal contextMenuRequested()
    signal saveAsRequested()
    signal zoomRequested(int step)

    height: ListView.view ? ListView.view.height : 0
    width: ListView.view ? ListView.view.width : 0

    function openFile(path) {
        if (!_doc.load(path))
            return false
        body.cursorPosition = 0
        _flick.contentY = 0
        _flick.contentX = 0
        return true
    }

    function selectRange(start, end) {
        body.select(start, end)
    }

    function goToLine(line) {
        body.cursorPosition = _doc.positionOfLine(line)
        body.forceActiveFocus()
    }

    function forceActiveFocus() {
        body.forceActiveFocus()
    }

    DocumentHandler {
        id: _doc
        document: body.textDocument
        // selectAll() moves the cursor without cursorPositionChanged: also
        // follow the selection
        cursorPosition: body.selectionEnd >= 0 && body.selectionStart >= 0 ? body.cursorPosition : 0
        darkTheme: LingmoUI.Theme.darkMode
        highlightSyntax: control.settings ? control.settings.highlightSyntax : true
        matchColor: LingmoUI.Theme.darkMode ? Qt.rgba(1.0, 0.78, 0.2, 0.38) : Qt.rgba(1.0, 0.8, 0.0, 0.45)
    }

    FontMetrics {
        id: _metrics
        font: body.font
    }

    Rectangle {
        anchors.fill: parent
        color: LingmoUI.Theme.backgroundColor
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // The file changed or went away on disk
        LingmoUI.Banner {
            Layout.fillWidth: true
            Layout.margins: LingmoUI.Units.smallSpacing
            visible: _doc.diskState !== DocumentHandler.DiskOk
            type: _doc.diskState === DocumentHandler.DiskDeleted ? 3 : 2
            closable: false
            title: _doc.diskState === DocumentHandler.DiskDeleted
                   ? qsTr("“%1” was deleted or moved").arg(control.displayName)
                   : qsTr("“%1” was changed by another program").arg(control.displayName)
            text: _doc.diskState === DocumentHandler.DiskDeleted
                  ? qsTr("Save it to keep the text you have here.")
                  : (control.modified ? qsTr("Reload it to see the new version (your unsaved changes here will be lost), or keep your version.")
                                      : qsTr("Reload it to see the new version, or keep your version."))

            LingmoUI.ActionButton {
                text: qsTr("Reload")
                visible: _doc.diskState === DocumentHandler.DiskChanged
                primary: true
                onClicked: {
                    const line = _doc.cursorLine
                    if (_doc.reload())
                        control.goToLine(line)
                    else
                        control.errorText = _doc.lastError
                }
            }

            LingmoUI.ActionButton {
                text: _doc.diskState === DocumentHandler.DiskDeleted ? qsTr("Save") : qsTr("Keep Mine")
                onClicked: {
                    if (_doc.diskState === DocumentHandler.DiskDeleted && !_doc.save())
                        control.errorText = _doc.lastError
                    else
                        _doc.ignoreDiskChange()
                }
            }

            LingmoUI.ActionButton {
                text: qsTr("Ignore")
                visible: _doc.diskState === DocumentHandler.DiskDeleted
                onClicked: _doc.ignoreDiskChange()
            }
        }

        // Could not save
        LingmoUI.Banner {
            Layout.fillWidth: true
            Layout.margins: LingmoUI.Units.smallSpacing
            type: 3
            title: control.errorText !== "" ? qsTr("Not saved") : ""
            text: control.errorText
            onClosed: control.errorText = ""

            LingmoUI.ActionButton {
                text: qsTr("Save As…")
                onClicked: {
                    control.errorText = ""
                    control.saveAsRequested()
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            LineNumberArea {
                id: _gutter
                Layout.fillHeight: true
                Layout.preferredWidth: implicitWidth
                visible: control.settings ? control.settings.showLineNumbers : true
                document: body.textDocument
                contentY: _flick.contentY
                topPadding: body.topPadding
                currentLine: _doc.cursorLine
                font: body.font
                color: LingmoUI.Theme.disabledTextColor
                currentColor: LingmoUI.Theme.textColor
            }

            Flickable {
                id: _flick
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                boundsMovement: Flickable.StopAtBounds

                ScrollBar.vertical: ScrollBar { }
                ScrollBar.horizontal: ScrollBar { }

                // Ctrl + wheel: zoom
                WheelHandler {
                    acceptedModifiers: Qt.ControlModifier
                    onWheel: function(event) {
                        if (event.angleDelta.y > 0)
                            control.zoomRequested(1)
                        else if (event.angleDelta.y < 0)
                            control.zoomRequested(-1)
                    }
                }

                TextArea.flickable: TextArea {
                    id: body
                    focus: true
                    textFormat: TextEdit.PlainText
                    wrapMode: control.settings && control.settings.wordWrap ? TextEdit.Wrap : TextEdit.NoWrap
                    selectByMouse: true
                    selectByKeyboard: true
                    persistentSelection: true
                    activeFocusOnPress: true

                    font.family: monospaceFamily
                    font.pointSize: control.settings ? control.settings.fontSize : 11
                    tabStopDistance: _metrics.advanceWidth(" ") * 4

                    leftPadding: LingmoUI.Units.smallSpacing * 1.5
                    rightPadding: LingmoUI.Units.largeSpacing
                    topPadding: LingmoUI.Units.smallSpacing
                    bottomPadding: LingmoUI.Units.largeSpacing

                    color: LingmoUI.Theme.textColor
                    selectionColor: LingmoUI.Theme.highlightColor
                    selectedTextColor: LingmoUI.Theme.highlightedTextColor

                    // Our own menu (LingmoUI.DesktopMenu) instead of a style's
                    ContextMenu.menu: null

                    background: Item { }

                    // Current line, behind the text
                    Rectangle {
                        z: -1
                        x: 0
                        y: body.cursorRectangle.y
                        width: Math.max(body.width, _flick.width)
                        height: body.cursorRectangle.height
                        visible: control.settings && control.settings.highlightCurrentLine
                                 && body.selectionStart === body.selectionEnd
                        color: LingmoUI.Theme.darkMode ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(0, 0, 0, 0.045)
                    }

                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: function(eventPoint) {
                            const pos = body.positionAt(eventPoint.position.x, eventPoint.position.y)
                            // Outside the selection: the menu acts where the click was
                            if (pos < body.selectionStart || pos > body.selectionEnd)
                                body.cursorPosition = pos
                            body.forceActiveFocus()
                            control.contextMenuRequested()
                        }
                    }
                }
            }
        }
    }
}
