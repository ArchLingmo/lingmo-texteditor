/*
 * Copyright (C) 2026 Lingmo OS Team.
 */

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import LingmoUI.CompatibleModule 3.0 as LingmoUI

// Find (Ctrl+F) and replace (Ctrl+H) for the current document: every match
// highlighted, a match count, next/previous, match case and whole words.
Rectangle {
    id: bar

    // The TextEditor being searched
    property Item editor: null
    property bool replaceMode: false
    property bool caseSensitive: false
    property bool wholeWords: false
    readonly property bool active: visible

    signal replacedAll(int count)

    visible: false
    implicitHeight: _column.implicitHeight + LingmoUI.Units.smallSpacing * 2
    color: LingmoUI.Theme.secondBackgroundColor

    // The previous editor loses its highlight; the new one gets the search
    property Item _searched: null
    onEditorChanged: apply()
    onCaseSensitiveChanged: apply()
    onWholeWordsChanged: apply()

    function openBar(replace) {
        replaceMode = replace
        if (editor) {
            const selected = editor.textArea.selectedText
            // A selection on one line becomes the query
            if (selected !== "" && selected.indexOf(" ") < 0 && selected.indexOf("\n") < 0)
                _findField.text = selected
        }
        visible = true
        apply()
        _findField.selectAll()
        _findField.forceActiveFocus()
    }

    function closeBar() {
        visible = false
        apply()
        if (editor)
            editor.forceActiveFocus()
    }

    function apply() {
        if (_searched && _searched !== editor)
            _searched.handler.setSearch("", false, false)
        _searched = editor
        if (editor)
            editor.handler.setSearch(visible ? _findField.text : "", caseSensitive, wholeWords)
    }

    function find(forward) {
        if (!editor || _findField.text === "")
            return
        const ta = editor.textArea
        const r = editor.handler.findNext(ta.selectionStart, ta.selectionEnd, forward)
        if (r.start !== undefined)
            editor.selectRange(r.start, r.end)
    }

    // While typing: the first match from where the selection starts
    function findAsYouType() {
        apply()
        if (!editor || _findField.text === "")
            return
        const ta = editor.textArea
        const r = editor.handler.findNext(ta.selectionStart, ta.selectionStart, true)
        if (r.start !== undefined)
            editor.selectRange(r.start, r.end)
    }

    function replaceOne() {
        if (!editor || _findField.text === "")
            return
        const ta = editor.textArea
        const r = editor.handler.replace(ta.selectionStart, ta.selectionEnd, _replaceField.text)
        if (r.start !== undefined)
            editor.selectRange(r.start, r.end)
    }

    function replaceEverything() {
        if (!editor || _findField.text === "")
            return
        bar.replacedAll(editor.handler.replaceAll(_replaceField.text))
    }

    // Separator line above
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 1
        color: LingmoUI.Theme.darkMode ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
    }

    ColumnLayout {
        id: _column
        anchors.fill: parent
        anchors.leftMargin: LingmoUI.Units.largeSpacing
        anchors.rightMargin: LingmoUI.Units.smallSpacing
        anchors.topMargin: LingmoUI.Units.smallSpacing
        anchors.bottomMargin: LingmoUI.Units.smallSpacing
        spacing: LingmoUI.Units.smallSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: LingmoUI.Units.smallSpacing

            TextField {
                id: _findField
                Layout.preferredWidth: 260
                Layout.preferredHeight: LingmoUI.Units.smallControlHeight + 4
                placeholderText: qsTr("Find")
                selectByMouse: true
                onTextEdited: bar.findAsYouType()
                Keys.onReturnPressed: function(event) { bar.find(!(event.modifiers & Qt.ShiftModifier)) }
                Keys.onEnterPressed: function(event) { bar.find(!(event.modifiers & Qt.ShiftModifier)) }
                Keys.onEscapePressed: bar.closeBar()
            }

            Label {
                Layout.minimumWidth: 90
                text: {
                    if (!bar.editor || _findField.text === "")
                        return ""
                    const count = bar.editor.handler.matchCount
                    if (count === 0)
                        return qsTr("No results")
                    const shown = count >= 10000 ? "10000+" : String(count)
                    const current = bar.editor.handler.currentMatch
                    if (current > 0)
                        return qsTr("%1 of %2").arg(current).arg(shown)
                    return count >= 10000 ? qsTr("10000+ matches") : qsTr("%n match(es)", "", count)
                }
                color: _findField.text !== "" && bar.editor && bar.editor.handler.matchCount === 0
                       ? LingmoUI.Theme.errorColor : LingmoUI.Theme.secondaryTextColor
                font.pointSize: LingmoUI.Units.fontCaption
            }

            LingmoUI.IconButton {
                iconName: "go-up"
                tipText: qsTr("Previous (Shift+Enter)")
                enabled: bar.editor !== null && bar.editor.handler.matchCount > 0
                onClicked: bar.find(false)
            }

            LingmoUI.IconButton {
                iconName: "go-down"
                tipText: qsTr("Next (Enter)")
                enabled: bar.editor !== null && bar.editor.handler.matchCount > 0
                onClicked: bar.find(true)
            }

            CheckBox {
                text: qsTr("Match case")
                checked: bar.caseSensitive
                onToggled: bar.caseSensitive = checked
                focusPolicy: Qt.TabFocus
            }

            CheckBox {
                text: qsTr("Whole words")
                checked: bar.wholeWords
                onToggled: bar.wholeWords = checked
                focusPolicy: Qt.TabFocus
            }

            Item { Layout.fillWidth: true }

            LingmoUI.IconButton {
                iconName: "edit-find-replace"
                tipText: qsTr("Replace (Ctrl+H)")
                checkable: true
                checked: bar.replaceMode
                visible: !bar.replaceMode
                onClicked: bar.replaceMode = true
            }

            LingmoUI.IconButton {
                iconName: "window-close-symbolic"
                iconColor: LingmoUI.Theme.textColor
                tipText: qsTr("Close (Esc)")
                onClicked: bar.closeBar()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: bar.replaceMode
            spacing: LingmoUI.Units.smallSpacing

            TextField {
                id: _replaceField
                Layout.preferredWidth: 260
                Layout.preferredHeight: LingmoUI.Units.smallControlHeight + 4
                placeholderText: qsTr("Replace with")
                selectByMouse: true
                Keys.onReturnPressed: bar.replaceOne()
                Keys.onEnterPressed: bar.replaceOne()
                Keys.onEscapePressed: bar.closeBar()
            }

            LingmoUI.ActionButton {
                text: qsTr("Replace")
                enabled: _findField.text !== ""
                onClicked: bar.replaceOne()
            }

            LingmoUI.ActionButton {
                text: qsTr("Replace All")
                enabled: _findField.text !== ""
                onClicked: bar.replaceEverything()
            }

            Item { Layout.fillWidth: true }
        }
    }
}
