/*
 * Copyright (C) 2023 - 2026 LingmoOS Team.
 */

import QtCore
import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import Qt.labs.platform as Platform
import LingmoUI.CompatibleModule 3.0 as LingmoUI
import Lingmo.TextEditor 1.0

LingmoUI.Window {
    id: root

    width: appSettings.windowWidth
    height: appSettings.windowHeight
    minimumWidth: 480
    minimumHeight: 320
    visible: true
    title: editor ? (editor.modified ? "*" : "") + editor.displayName + " — " + qsTr("Text Editor")
                  : qsTr("Text Editor")

    // Same window treatment as lingmo-settings / lingmo-filemanager
    background.opacity: LingmoUI.Theme.darkMode ? 0.92 : 0.98
    header.height: LingmoUI.Units.windowHeaderHeight

    // The current document (a TextEditor) and its TextArea
    readonly property Item editor: _tabs.currentItem
    readonly property Item textArea: editor ? editor.textArea : null
    // A modal dialog is up: no shortcuts behind it
    readonly property bool dialogOpen: _saveChanges.visible || _goToLine.visible
    property bool quitting: false
    property int untitledCount: 0
    property var recentFiles: []

    Settings {
        id: appSettings
        category: "Editor"
        property int windowWidth: 900
        property int windowHeight: 640
        property bool windowMaximized: false
        property bool wordWrap: true
        property bool showLineNumbers: true
        property bool highlightCurrentLine: true
        property bool highlightSyntax: true
        property real fontSize: defaultFontSize
        // JSON list of paths (QSettings turns a one-item list into a string)
        property string recentFilesJson: "[]"
    }

    // ------------------------------------------------------------ documents

    // Called by main.cpp with the command line files
    function openFiles(paths) {
        for (let i = 0; i < paths.length; ++i)
            openPath(paths[i], true)
        if (_tabs.count === 0)
            newTab()
    }

    function editorAt(index) {
        return _tabs.itemAt(index)
    }

    function indexOfEditor(ed) {
        for (let i = 0; i < _tabs.count; ++i) {
            if (_tabs.itemAt(i) === ed)
                return i
        }
        return -1
    }

    // forFile: about to load a file, so no "Untitled" number is used up
    function newTab(forFile) {
        let name = ""
        if (!forFile) {
            untitledCount += 1
            name = untitledCount === 1 ? qsTr("Untitled") : qsTr("Untitled %1").arg(untitledCount)
        }
        const ed = _editorComponent.createObject(_tabs, { untitledName: name })
        _tabs.addItem(ed)
        _tabs.currentIndex = _tabs.count - 1
        ed.forceActiveFocus()
        return ed
    }

    // createIfMissing: a path from the command line that doesn't exist yet is
    // a new file, saved there
    function openPath(path, createIfMissing) {
        if (!path)
            return
        for (let i = 0; i < _tabs.count; ++i) {
            if (editorAt(i).filePath === path) {
                _tabs.currentIndex = i
                editorAt(i).forceActiveFocus()
                return
            }
        }

        if (!fileHelper.exists(path)) {
            if (createIfMissing) {
                const created = newTab(true)
                created.handler.assignPath(path)
            } else {
                removeRecent(path)
                notify(qsTr("“%1” no longer exists").arg(fileHelper.displayPath(path)))
            }
            return
        }

        // An untouched empty "Untitled" tab is reused
        const reuse = editor && editor.filePath === "" && !editor.modified && editor.handler.empty
        const ed = reuse ? editor : newTab(true)
        if (ed.openFile(path)) {
            addRecent(path)
            ed.forceActiveFocus()
        } else {
            notify(ed.handler.lastError)
            if (!reuse)
                _tabs.closeTab(indexOfEditor(ed))
        }
    }

    function showOpenDialog() {
        _openDialog.folder = editor && editor.filePath !== "" ? fileHelper.folderOf(editor.filePath)
                                                              : fileHelper.defaultFolder()
        _openDialog.open()
    }

    // callback(ok) once saved, or not (error, dialog cancelled)
    function saveEditor(ed, callback) {
        if (!ed)
            return
        if (ed.filePath === "") {
            saveEditorAs(ed, callback)
            return
        }
        const ok = ed.handler.save()
        if (ok) {
            ed.errorText = ""
            addRecent(ed.filePath)
        } else {
            ed.errorText = ed.handler.lastError
        }
        if (callback)
            callback(ok)
    }

    function saveEditorAs(ed, callback) {
        if (!ed)
            return
        _saveDialog.editor = ed
        _saveDialog.callback = callback || null
        if (ed.filePath !== "") {
            _saveDialog.folder = fileHelper.folderOf(ed.filePath)
            _saveDialog.currentFile = fileHelper.toUrl(ed.filePath)
        } else {
            const folder = fileHelper.defaultFolder()
            _saveDialog.folder = folder
            _saveDialog.currentFile = folder + "/" + ed.untitledName + ".txt"
        }
        _saveDialog.open()
    }

    // Asks about unsaved changes; done(true) when the document may go
    function confirmClose(ed, done) {
        if (!ed.modified) {
            done(true)
            return
        }
        _tabs.currentIndex = indexOfEditor(ed)
        _saveChanges.ask(ed.displayName, function(choice) {
            if (choice === "save")
                saveEditor(ed, done)
            else
                done(choice === "discard")
        })
    }

    function closeTab(index) {
        const ed = editorAt(index)
        if (!ed)
            return
        confirmClose(ed, function(ok) {
            if (!ok)
                return
            _tabs.closeTab(indexOfEditor(ed))
            if (_tabs.count === 0) {
                quitting = true
                root.close()
            } else if (editor) {
                editor.forceActiveFocus()
            }
        })
    }

    // One modified document after the other; done() when all may go
    function confirmAll(index, done) {
        if (index >= _tabs.count) {
            done()
            return
        }
        confirmClose(editorAt(index), function(ok) {
            if (ok)
                confirmAll(index + 1, done)
        })
    }

    onClosing: function(close) {
        if (!quitting) {
            for (let i = 0; i < _tabs.count; ++i) {
                if (editorAt(i).modified) {
                    close.accepted = false
                    confirmAll(0, function() {
                        quitting = true
                        root.close()
                    })
                    return
                }
            }
        }
        appSettings.windowMaximized = root.isMaximized
        if (!root.isMaximized && !root.isFullScreen) {
            appSettings.windowWidth = root.width
            appSettings.windowHeight = root.height
        }
    }

    function switchTab(step) {
        if (_tabs.count < 2)
            return
        _tabs.currentIndex = (_tabs.currentIndex + step + _tabs.count) % _tabs.count
        editor.forceActiveFocus()
    }

    // ------------------------------------------------------------ recent files

    function addRecent(path) {
        const list = recentFiles.filter(function(p) { return p !== path })
        list.unshift(path)
        setRecent(list.slice(0, 10))
    }

    function removeRecent(path) {
        setRecent(recentFiles.filter(function(p) { return p !== path }))
    }

    function setRecent(list) {
        recentFiles = list
        appSettings.recentFilesJson = JSON.stringify(list)
    }

    // ------------------------------------------------------------ view

    function zoom(step) {
        appSettings.fontSize = Math.max(6, Math.min(48, Math.round(appSettings.fontSize) + step))
    }

    function resetZoom() {
        appSettings.fontSize = defaultFontSize
    }

    // Passive notification (LingmoUI.Toast is not usable on Qt 6 yet)
    function notify(message) {
        _toast.text = message
        _toastTimer.restart()
        _toast.open()
    }

    Component.onCompleted: {
        try {
            const list = JSON.parse(appSettings.recentFilesJson)
            if (Array.isArray(list))
                recentFiles = list
        } catch (e) {
        }
        if (appSettings.windowMaximized)
            root.showMaximized()
    }

    // Back to the app: maybe a file changed meanwhile
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive)
                return
            for (let i = 0; i < _tabs.count; ++i)
                editorAt(i).handler.checkDisk()
        }
    }

    // ------------------------------------------------------------ shortcuts

    Shortcut { sequences: [StandardKey.New, "Ctrl+T"]; enabled: !root.dialogOpen; onActivated: root.newTab() }
    Shortcut { sequences: [StandardKey.Open]; enabled: !root.dialogOpen; onActivated: root.showOpenDialog() }
    Shortcut { sequences: [StandardKey.Save]; enabled: !root.dialogOpen; onActivated: root.saveEditor(root.editor) }
    Shortcut { sequence: "Ctrl+Shift+S"; enabled: !root.dialogOpen; onActivated: root.saveEditorAs(root.editor) }
    Shortcut { sequence: "Ctrl+W"; enabled: !root.dialogOpen; onActivated: root.closeTab(_tabs.currentIndex) }
    Shortcut { sequence: "Ctrl+Q"; enabled: !root.dialogOpen; onActivated: root.close() }
    Shortcut { sequence: "Ctrl+F"; enabled: !root.dialogOpen; onActivated: _findBar.openBar(false) }
    Shortcut { sequence: "Ctrl+H"; enabled: !root.dialogOpen; onActivated: _findBar.openBar(true) }
    Shortcut { sequence: "Ctrl+G"; enabled: !root.dialogOpen; onActivated: _goToLine.openFor(root.editor) }
    Shortcut { sequence: "F3"; enabled: !root.dialogOpen && _findBar.visible; onActivated: _findBar.find(true) }
    Shortcut { sequence: "Shift+F3"; enabled: !root.dialogOpen && _findBar.visible; onActivated: _findBar.find(false) }
    Shortcut { sequence: "Escape"; enabled: !root.dialogOpen && _findBar.visible; onActivated: _findBar.closeBar() }
    // The text area does these itself when it has the focus
    Shortcut { sequences: ["Ctrl+Y", "Ctrl+Shift+Z"]; enabled: !root.dialogOpen && root.textArea !== null; onActivated: root.textArea.redo() }
    Shortcut { sequences: [StandardKey.ZoomIn, "Ctrl+="]; enabled: !root.dialogOpen; onActivated: root.zoom(1) }
    Shortcut { sequences: [StandardKey.ZoomOut]; enabled: !root.dialogOpen; onActivated: root.zoom(-1) }
    Shortcut { sequence: "Ctrl+0"; enabled: !root.dialogOpen; onActivated: root.resetZoom() }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: !root.dialogOpen; onActivated: root.switchTab(1) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; enabled: !root.dialogOpen; onActivated: root.switchTab(-1) }

    // ------------------------------------------------------------ title bar

    headerItem: Item {
        RowLayout {
            anchors.fill: parent
            anchors.rightMargin: LingmoUI.Units.smallSpacing
            spacing: 2

            LingmoUI.IconButton {
                iconName: "document-open"
                tipText: qsTr("Open (Ctrl+O)")
                onClicked: root.showOpenDialog()
            }

            LingmoUI.IconButton {
                id: _recentButton
                iconName: "document-open-recent"
                tipText: qsTr("Recent Files")
                ToolTip.visible: hovered && !_recentMenu.visible
                onClicked: _recentMenu.popup(_recentButton, 0, _recentButton.height + 4)
            }

            LingmoUI.IconButton {
                iconName: "document-save"
                tipText: qsTr("Save (Ctrl+S)")
                enabled: root.editor !== null && (root.editor.modified || root.editor.filePath === "")
                onClicked: root.saveEditor(root.editor)
            }

            LingmoUI.TabBar {
                id: _tabBar
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: LingmoUI.Units.smallSpacing
                Layout.topMargin: LingmoUI.Units.smallSpacing / 2
                Layout.bottomMargin: LingmoUI.Units.smallSpacing / 2

                model: _tabs.count
                currentIndex: _tabs.currentIndex

                onNewTabClicked: root.newTab()

                delegate: LingmoUI.TabButton {
                    id: _tabButton
                    readonly property Item tabEditor: _tabs.itemAt(index)
                    text: tabEditor ? tabEditor.tabName : ""
                    font.pointSize: LingmoUI.Units.fontBody
                    implicitHeight: _tabBar.height
                    implicitWidth: Math.min(Math.max(120, (_tabBar.width - 40) / Math.max(1, _tabBar.count)),
                                            _tabButton.contentWidth)
                    checked: _tabs.currentIndex === index

                    ToolTip.delay: 800
                    ToolTip.timeout: 5000
                    ToolTip.visible: hovered && tabEditor !== null && tabEditor.filePath !== ""
                    ToolTip.text: tabEditor ? fileHelper.displayPath(tabEditor.filePath) : ""

                    onClicked: {
                        _tabs.currentIndex = index
                        root.editor.forceActiveFocus()
                    }
                    onCloseClicked: root.closeTab(index)
                }
            }

            LingmoUI.IconButton {
                iconName: "system-search-symbolic"
                iconColor: LingmoUI.Theme.textColor
                tipText: qsTr("Find (Ctrl+F)")
                checkable: true
                checked: _findBar.visible
                onClicked: _findBar.visible ? _findBar.closeBar() : _findBar.openBar(false)
            }

            LingmoUI.IconButton {
                id: _menuButton
                iconName: "open-menu"
                tipText: qsTr("Menu")
                ToolTip.visible: hovered && !_mainMenu.visible
                onClicked: _mainMenu.popup(_menuButton, _menuButton.width - _mainMenu.width, _menuButton.height + 4)
            }
        }
    }

    // ------------------------------------------------------------ content

    DropArea {
        anchors.fill: parent
        onDropped: function(drop) {
            if (!drop.hasUrls)
                return
            for (let i = 0; i < drop.urls.length; ++i)
                root.openPath(fileHelper.toLocalFile(drop.urls[i]), false)
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        LingmoUI.TabView {
            id: _tabs
            Layout.fillWidth: true
            Layout.fillHeight: true
        }

        FindBar {
            id: _findBar
            Layout.fillWidth: true
            editor: root.editor
            onReplacedAll: function(count) {
                root.notify(count === 0 ? qsTr("Nothing to replace")
                                        : qsTr("%n replacement(s) made", "", count))
            }
        }

        // Status bar
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 26
            color: LingmoUI.Theme.secondBackgroundColor

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 1
                color: LingmoUI.Theme.darkMode ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: LingmoUI.Units.largeSpacing
                anchors.rightMargin: LingmoUI.Units.smallSpacing
                spacing: LingmoUI.Units.smallSpacing

                StatusButton {
                    text: root.editor ? qsTr("Line %1, Column %2").arg(root.editor.handler.cursorLine)
                                                                 .arg(root.editor.handler.cursorColumn) : ""
                    tipText: qsTr("Go to Line (Ctrl+G)")
                    onClicked: _goToLine.openFor(root.editor)
                }

                Item { Layout.fillWidth: true }

                StatusButton {
                    visible: Math.round(appSettings.fontSize) !== Math.round(defaultFontSize)
                    text: Math.round(appSettings.fontSize / defaultFontSize * 100) + "%"
                    tipText: qsTr("Reset Zoom (Ctrl+0)")
                    onClicked: root.resetZoom()
                }

                StatusButton {
                    visible: root.editor !== null && root.editor.handler.syntaxName !== ""
                    text: root.editor ? root.editor.handler.syntaxName : ""
                    interactive: false
                }

                StatusButton {
                    id: _encodingButton
                    text: root.editor ? root.editor.handler.encoding : ""
                    tipText: qsTr("Encoding used when saving")
                    onClicked: _encodingMenu.popup(_encodingButton, _encodingButton.width - _encodingMenu.width,
                                                   -_encodingMenu.height - 4)
                }

                StatusButton {
                    id: _lineEndingButton
                    text: root.editor ? root.editor.handler.lineEnding : ""
                    tipText: qsTr("Line endings used when saving")
                    onClicked: _lineEndingMenu.popup(_lineEndingButton, _lineEndingButton.width - _lineEndingMenu.width,
                                                     -_lineEndingMenu.height - 4)
                }
            }
        }
    }

    component StatusButton: Rectangle {
        id: _statusButton
        property alias text: _statusLabel.text
        property string tipText: ""
        property bool interactive: true
        signal clicked()

        implicitWidth: _statusLabel.implicitWidth + LingmoUI.Units.largeSpacing
        implicitHeight: 22
        radius: LingmoUI.Theme.smallRadius
        color: interactive && _statusMouse.pressed ? LingmoUI.Theme.pressedColor
             : interactive && _statusMouse.containsMouse ? LingmoUI.Theme.hoverColor : "transparent"

        Label {
            id: _statusLabel
            anchors.centerIn: parent
            color: LingmoUI.Theme.secondaryTextColor
            font.pointSize: LingmoUI.Units.fontCaption
        }

        MouseArea {
            id: _statusMouse
            anchors.fill: parent
            enabled: _statusButton.interactive
            hoverEnabled: true
            onClicked: _statusButton.clicked()
        }

        ToolTip.visible: _statusMouse.containsMouse && tipText !== ""
        ToolTip.text: tipText
        ToolTip.delay: 600
    }

    // Checkable menu entry whose check mark always mirrors "on" (a click would
    // otherwise replace the binding with a plain toggle)
    component CheckEntry: MenuEntry {
        id: _checkEntry
        property bool on: false
        signal chosen()
        checkable: true
        checked: on
        onTriggered: {
            chosen()
            _checkEntry.checked = Qt.binding(function() { return _checkEntry.on })
        }
    }

    Component {
        id: _editorComponent

        TextEditor {
            id: _editorItem
            settings: appSettings
            onContextMenuRequested: _editMenu.popup()
            onSaveAsRequested: root.saveEditorAs(_editorItem)
            onZoomRequested: function(step) { root.zoom(step) }
        }
    }

    // ------------------------------------------------------------ menus

    // Menus are LingmoStyle's Menu: an in-window popup. (LingmoUI.DesktopMenu,
    // a separate popup window, leaves this window deaf to mouse clicks on
    // Wayland once an item has been chosen.)

    // Right click in the text
    AppMenu {
        id: _editMenu

        MenuEntry {
            text: qsTr("Undo")
            shortcut: "Ctrl+Z"
            enabled: root.textArea !== null && root.textArea.canUndo
            onTriggered: root.textArea.undo()
        }
        MenuEntry {
            text: qsTr("Redo")
            shortcut: "Ctrl+Shift+Z"
            enabled: root.textArea !== null && root.textArea.canRedo
            onTriggered: root.textArea.redo()
        }
        MenuSeparator {}
        MenuEntry {
            text: qsTr("Cut")
            shortcut: "Ctrl+X"
            enabled: root.textArea !== null && root.textArea.selectedText !== ""
            onTriggered: root.textArea.cut()
        }
        MenuEntry {
            text: qsTr("Copy")
            shortcut: "Ctrl+C"
            enabled: root.textArea !== null && root.textArea.selectedText !== ""
            onTriggered: root.textArea.copy()
        }
        MenuEntry {
            text: qsTr("Paste")
            shortcut: "Ctrl+V"
            enabled: root.textArea !== null && root.textArea.canPaste
            onTriggered: root.textArea.paste()
        }
        MenuEntry {
            text: qsTr("Delete")
            shortcut: "Del"
            enabled: root.textArea !== null && root.textArea.selectedText !== ""
            onTriggered: root.textArea.remove(root.textArea.selectionStart, root.textArea.selectionEnd)
        }
        MenuSeparator {}
        MenuEntry {
            text: qsTr("Select All")
            shortcut: "Ctrl+A"
            onTriggered: root.textArea.selectAll()
        }
        MenuSeparator {}
        MenuEntry {
            text: qsTr("Find…")
            shortcut: "Ctrl+F"
            onTriggered: _findBar.openBar(false)
        }
        MenuEntry {
            text: qsTr("Replace…")
            shortcut: "Ctrl+H"
            onTriggered: _findBar.openBar(true)
        }
    }

    // Title bar menu
    AppMenu {
        id: _mainMenu

        MenuEntry { text: qsTr("New"); shortcut: "Ctrl+N"; onTriggered: root.newTab() }
        MenuEntry { text: qsTr("Open…"); shortcut: "Ctrl+O"; onTriggered: root.showOpenDialog() }
        MenuEntry { text: qsTr("Save"); shortcut: "Ctrl+S"; onTriggered: root.saveEditor(root.editor) }
        MenuEntry { text: qsTr("Save As…"); shortcut: "Ctrl+Shift+S"; onTriggered: root.saveEditorAs(root.editor) }
        MenuEntry { text: qsTr("Close Tab"); shortcut: "Ctrl+W"; onTriggered: root.closeTab(_tabs.currentIndex) }
        MenuSeparator {}
        MenuEntry { text: qsTr("Find…"); shortcut: "Ctrl+F"; onTriggered: _findBar.openBar(false) }
        MenuEntry { text: qsTr("Replace…"); shortcut: "Ctrl+H"; onTriggered: _findBar.openBar(true) }
        MenuEntry { text: qsTr("Go to Line…"); shortcut: "Ctrl+G"; onTriggered: _goToLine.openFor(root.editor) }
        MenuSeparator {}
        CheckEntry {
            text: qsTr("Word Wrap")
            on: appSettings.wordWrap
            onChosen: appSettings.wordWrap = !appSettings.wordWrap
        }
        CheckEntry {
            text: qsTr("Line Numbers")
            on: appSettings.showLineNumbers
            onChosen: appSettings.showLineNumbers = !appSettings.showLineNumbers
        }
        CheckEntry {
            text: qsTr("Highlight Current Line")
            on: appSettings.highlightCurrentLine
            onChosen: appSettings.highlightCurrentLine = !appSettings.highlightCurrentLine
        }
        CheckEntry {
            text: qsTr("Syntax Highlighting")
            on: appSettings.highlightSyntax
            onChosen: appSettings.highlightSyntax = !appSettings.highlightSyntax
        }
        MenuSeparator {}
        MenuEntry { text: qsTr("Zoom In"); shortcut: "Ctrl++"; onTriggered: root.zoom(1) }
        MenuEntry { text: qsTr("Zoom Out"); shortcut: "Ctrl+-"; onTriggered: root.zoom(-1) }
        MenuEntry { text: qsTr("Reset Zoom"); shortcut: "Ctrl+0"; onTriggered: root.resetZoom() }
        MenuSeparator {}
        MenuEntry { text: qsTr("About Text Editor"); onTriggered: _aboutDialog.show() }
        MenuEntry { text: qsTr("Quit"); shortcut: "Ctrl+Q"; onTriggered: root.close() }
    }

    AppMenu {
        id: _recentMenu

        MenuEntry {
            text: qsTr("No recent files")
            enabled: false
            visible: root.recentFiles.length === 0
            height: visible ? implicitHeight : 0
        }

        Instantiator {
            model: root.recentFiles
            delegate: MenuEntry {
                required property string modelData
                text: fileHelper.displayPath(modelData)
                onTriggered: root.openPath(modelData, false)
            }
            onObjectAdded: function(index, object) { _recentMenu.insertItem(index + 1, object) }
            onObjectRemoved: function(index, object) { _recentMenu.removeItem(object) }
        }

        MenuSeparator {
            visible: root.recentFiles.length > 0
            height: visible ? implicitHeight : 0
        }

        MenuEntry {
            text: qsTr("Clear List")
            visible: root.recentFiles.length > 0
            height: visible ? implicitHeight : 0
            onTriggered: root.setRecent([])
        }
    }

    AppMenu {
        id: _encodingMenu

        Instantiator {
            model: availableEncodings
            delegate: CheckEntry {
                required property string modelData
                text: modelData
                on: root.editor !== null && root.editor.handler.encoding === modelData
                onChosen: if (root.editor) root.editor.handler.encoding = modelData
            }
            onObjectAdded: function(index, object) { _encodingMenu.insertItem(index, object) }
            onObjectRemoved: function(index, object) { _encodingMenu.removeItem(object) }
        }
    }

    AppMenu {
        id: _lineEndingMenu

        CheckEntry {
            text: qsTr("Unix (LF)")
            on: root.editor !== null && root.editor.handler.lineEnding === "LF"
            onChosen: if (root.editor) root.editor.handler.lineEnding = "LF"
        }
        CheckEntry {
            text: qsTr("Windows (CRLF)")
            on: root.editor !== null && root.editor.handler.lineEnding === "CRLF"
            onChosen: if (root.editor) root.editor.handler.lineEnding = "CRLF"
        }
        CheckEntry {
            text: qsTr("Classic Mac (CR)")
            on: root.editor !== null && root.editor.handler.lineEnding === "CR"
            onChosen: if (root.editor) root.editor.handler.lineEnding = "CR"
        }
    }

    // ------------------------------------------------------------ dialogs

    Platform.FileDialog {
        id: _openDialog
        title: qsTr("Open")
        fileMode: Platform.FileDialog.OpenFiles
        nameFilters: [qsTr("All files (*)"), qsTr("Text files (*.txt *.md *.log *.csv *.json *.xml *.ini *.conf *.sh *.py)")]
        onAccepted: {
            for (let i = 0; i < files.length; ++i)
                root.openPath(fileHelper.toLocalFile(files[i]), false)
        }
    }

    Platform.FileDialog {
        id: _saveDialog
        title: qsTr("Save As")
        fileMode: Platform.FileDialog.SaveFile
        nameFilters: [qsTr("All files (*)")]

        property Item editor: null
        property var callback: null

        function finish(ok) {
            const cb = callback
            callback = null
            if (cb)
                cb(ok)
        }

        onAccepted: {
            const ed = editor
            const path = fileHelper.toLocalFile(file)
            const ok = ed !== null && ed.handler.saveAs(path)
            if (ok) {
                ed.errorText = ""
                root.addRecent(path)
            } else if (ed) {
                ed.errorText = ed.handler.lastError
            }
            finish(ok)
        }
        onRejected: finish(false)
    }

    SaveChangesDialog {
        id: _saveChanges
    }

    Popup {
        id: _goToLine

        property Item editor: null

        modal: true
        anchors.centerIn: Overlay.overlay
        width: 320

        function openFor(ed) {
            if (!ed)
                return
            editor = ed
            _lineField.text = ""
            open()
            _lineField.forceActiveFocus()
        }

        function go() {
            const line = parseInt(_lineField.text)
            if (!(line > 0))
                return
            const ed = editor
            close()
            ed.goToLine(line)
        }

        onClosed: if (editor) editor.forceActiveFocus()

        contentItem: ColumnLayout {
            spacing: LingmoUI.Units.largeSpacing

            Label {
                text: qsTr("Go to Line")
                color: LingmoUI.Theme.textColor
                font.pointSize: LingmoUI.Units.fontHeading
                font.weight: Font.DemiBold
            }

            TextField {
                id: _lineField
                Layout.fillWidth: true
                placeholderText: _goToLine.editor ? qsTr("Line number (1–%1)").arg(_goToLine.editor.handler.lineCount) : ""
                validator: IntValidator { bottom: 1 }
                inputMethodHints: Qt.ImhDigitsOnly
                selectByMouse: true
                onAccepted: _goToLine.go()
                Keys.onEscapePressed: _goToLine.close()
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: LingmoUI.Units.smallSpacing

                LingmoUI.ActionButton {
                    text: qsTr("Cancel")
                    onClicked: _goToLine.close()
                }
                LingmoUI.ActionButton {
                    text: qsTr("Go")
                    primary: true
                    enabled: _lineField.text !== ""
                    onClicked: _goToLine.go()
                }
            }
        }
    }

    LingmoUI.AboutDialog {
        id: _aboutDialog
        name: qsTr("Text Editor")
        description: qsTr("A simple text editor for Lingmo OS.")
        iconSource: "image://icontheme/lingmo-texteditor"
    }

    // Passive notification
    Popup {
        id: _toast
        parent: Overlay.overlay
        x: Math.round((root.width - width) / 2)
        y: root.height - height - 26 - LingmoUI.Units.largeSpacing * 2
        modal: false
        focus: false
        closePolicy: Popup.NoAutoClose
        padding: LingmoUI.Units.largeSpacing

        property alias text: _toastLabel.text

        background: Rectangle {
            radius: LingmoUI.Theme.mediumRadius
            color: LingmoUI.Theme.secondBackgroundColor
            border.width: 1
            border.color: LingmoUI.Theme.borderColor

            LingmoUI.Elevation {
                anchors.fill: parent
                z: -1
                level: 2
                radius: parent.radius
            }
        }

        contentItem: Label {
            id: _toastLabel
            color: LingmoUI.Theme.textColor
            font.pointSize: LingmoUI.Units.fontBody
        }

        Timer {
            id: _toastTimer
            interval: 3000
            onTriggered: _toast.close()
        }
    }
}
