/*
 * Copyright (C) 2023 - 2026 Lingmo OS Team.
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * any later version.
 */

#ifndef DOCUMENTHANDLER_H
#define DOCUMENTHANDLER_H

#include <QColor>
#include <QDateTime>
#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
#include <QRegularExpression>
#include <QTimer>
#include <QVariantMap>
#include <QVector>

QT_BEGIN_NAMESPACE
class QFileSystemWatcher;
class QTextDocument;
QT_END_NAMESPACE

class SearchHighlighter;

// One open document of the editor: reads and writes the file behind a
// TextArea's QTextDocument, keeping its encoding and line endings, watches it
// on disk, and does find / replace with all matches highlighted.
class DocumentHandler : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(int cursorPosition READ cursorPosition WRITE setCursorPosition NOTIFY cursorPositionChanged)

    Q_PROPERTY(QString filePath READ filePath NOTIFY filePathChanged)
    Q_PROPERTY(QString fileName READ fileName NOTIFY filePathChanged)
    Q_PROPERTY(bool modified READ modified NOTIFY modifiedChanged)
    Q_PROPERTY(bool empty READ empty NOTIFY emptyChanged)

    Q_PROPERTY(QString encoding READ encoding WRITE setEncoding NOTIFY encodingChanged)
    Q_PROPERTY(QString lineEnding READ lineEnding WRITE setLineEnding NOTIFY lineEndingChanged)

    Q_PROPERTY(int cursorLine READ cursorLine NOTIFY cursorPositionChanged)
    Q_PROPERTY(int cursorColumn READ cursorColumn NOTIFY cursorPositionChanged)
    Q_PROPERTY(int lineCount READ lineCount NOTIFY lineCountChanged)

    Q_PROPERTY(int diskState READ diskState NOTIFY diskStateChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)

    Q_PROPERTY(bool highlightSyntax READ highlightSyntax WRITE setHighlightSyntax NOTIFY highlightSyntaxChanged)
    Q_PROPERTY(bool darkTheme READ darkTheme WRITE setDarkTheme NOTIFY darkThemeChanged)
    Q_PROPERTY(QString syntaxName READ syntaxName NOTIFY syntaxNameChanged)

    Q_PROPERTY(QColor matchColor READ matchColor WRITE setMatchColor NOTIFY matchColorChanged)
    Q_PROPERTY(int matchCount READ matchCount NOTIFY matchesChanged)
    Q_PROPERTY(int currentMatch READ currentMatch NOTIFY matchesChanged)

public:
    enum DiskState { DiskOk = 0, DiskChanged = 1, DiskDeleted = 2 };
    Q_ENUM(DiskState)

    explicit DocumentHandler(QObject *parent = nullptr);
    ~DocumentHandler() override;

    QQuickTextDocument *document() const { return m_document; }
    void setDocument(QQuickTextDocument *document);

    int cursorPosition() const { return m_cursorPosition; }
    void setCursorPosition(int position);

    QString filePath() const { return m_filePath; }
    QString fileName() const;
    bool modified() const;
    bool empty() const;

    QString encoding() const { return m_encoding; }
    void setEncoding(const QString &encoding);
    QString lineEnding() const { return m_lineEnding; }
    void setLineEnding(const QString &lineEnding);

    int cursorLine() const;
    int cursorColumn() const;
    int lineCount() const;

    int diskState() const { return m_diskState; }
    QString lastError() const { return m_lastError; }

    bool highlightSyntax() const { return m_highlightSyntax; }
    void setHighlightSyntax(bool on);
    bool darkTheme() const { return m_darkTheme; }
    void setDarkTheme(bool dark);
    QString syntaxName() const { return m_syntaxName; }

    QColor matchColor() const { return m_matchColor; }
    void setMatchColor(const QColor &color);
    int matchCount() const;
    int currentMatch() const { return m_currentMatch; }

    // Encodings offered in the status bar menu
    Q_INVOKABLE static QStringList availableEncodings();

    // Reads path into the document. False (with lastError) if it can't be read
    // or looks binary.
    Q_INVOKABLE bool load(const QString &path);
    Q_INVOKABLE bool reload();
    // Binds the document to a file that doesn't exist yet (created on save)
    Q_INVOKABLE void assignPath(const QString &path);
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool saveAs(const QString &path);

    // Disk state: re-read the file's stamp; accept the current file as is
    Q_INVOKABLE void checkDisk();
    Q_INVOKABLE void ignoreDiskChange();

    // Find / replace. setSearch with an empty query clears the highlight.
    Q_INVOKABLE void setSearch(const QString &query, bool caseSensitive, bool wholeWords);
    // Next/previous match from a selection; returns {start, end} or an empty map
    Q_INVOKABLE QVariantMap findNext(int selectionStart, int selectionEnd, bool forward);
    // Replaces the selection if it is a match; returns the next match like findNext
    Q_INVOKABLE QVariantMap replace(int selectionStart, int selectionEnd, const QString &with);
    Q_INVOKABLE int replaceAll(const QString &with);

    // Position of the start of a 1-based line
    Q_INVOKABLE int positionOfLine(int line) const;

signals:
    void documentChanged();
    void cursorPositionChanged();
    void filePathChanged();
    void modifiedChanged();
    void emptyChanged();
    void encodingChanged();
    void lineEndingChanged();
    void lineCountChanged();
    void diskStateChanged();
    void lastErrorChanged();
    void highlightSyntaxChanged();
    void darkThemeChanged();
    void syntaxNameChanged();
    void matchColorChanged();
    void matchesChanged();

    void saved(const QString &path);

private:
    QTextDocument *textDocument() const;
    void setError(const QString &message);
    void setFilePath(const QString &path);
    void setDiskState(int state);
    void rememberDiskStamp();
    void watch();
    void updateSyntax();
    void updateMatches();
    int matchIndexAt(int start, int end) const;
    bool decode(const QByteArray &data, QString *text);

    QPointer<QQuickTextDocument> m_document;
    QFileSystemWatcher *m_watcher;
    SearchHighlighter *m_highlighter;

    int m_cursorPosition = 0;
    QString m_filePath;
    QString m_encoding = QStringLiteral("UTF-8");
    bool m_bom = false;
    QString m_lineEnding = QStringLiteral("LF");
    bool m_wasEmpty = true;

    int m_diskState = DiskOk;
    QDateTime m_diskModified;
    qint64 m_diskSize = -1;
    QString m_lastError;

    bool m_highlightSyntax = true;
    bool m_darkTheme = false;
    QString m_syntaxName;

    QColor m_matchColor = QColor(255, 200, 0, 110);
    QRegularExpression m_search;
    struct Match { int start; int length; };
    QVector<Match> m_matches;
    bool m_matchesDirty = false;
    int m_currentMatch = 0;
    QTimer m_matchTimer;
};

#endif // DOCUMENTHANDLER_H
