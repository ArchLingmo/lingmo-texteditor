/*
 * Copyright (C) 2023 - 2026 Lingmo OS Team.
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * any later version.
 */

#include "documenthandler.h"

#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QMimeDatabase>
#include <QSaveFile>
#include <QStringDecoder>
#include <QStringEncoder>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>

#include <KSyntaxHighlighting/Definition>
#include <KSyntaxHighlighting/Repository>
#include <KSyntaxHighlighting/SyntaxHighlighter>
#include <KSyntaxHighlighting/Theme>

#include <algorithm>

namespace {

// Loaded once (reading every syntax definition takes a while) and kept for the
// whole run.
KSyntaxHighlighting::Repository &repository()
{
    static auto *repo = new KSyntaxHighlighting::Repository;
    return *repo;
}

// More than this and the count shows "10000+": counting stays cheap
constexpr int MaxMatches = 10000;

} // namespace

// Syntax highlighting (when the file type is known) plus a background on every
// match of the current search
class SearchHighlighter : public KSyntaxHighlighting::SyntaxHighlighter
{
public:
    using KSyntaxHighlighting::SyntaxHighlighter::SyntaxHighlighter;

    QRegularExpression pattern;
    QColor color;

protected:
    void highlightBlock(const QString &text) override
    {
        if (definition().isValid())
            KSyntaxHighlighting::SyntaxHighlighter::highlightBlock(text);

        if (pattern.pattern().isEmpty() || !pattern.isValid())
            return;

        auto it = pattern.globalMatch(text);
        while (it.hasNext()) {
            const auto m = it.next();
            for (int i = m.capturedStart(); i < m.capturedEnd(); ++i) {
                QTextCharFormat f = format(i);
                f.setBackground(color);
                setFormat(i, 1, f);
            }
        }
    }
};

DocumentHandler::DocumentHandler(QObject *parent)
    : QObject(parent)
    , m_watcher(new QFileSystemWatcher(this))
    , m_highlighter(new SearchHighlighter(this))
{
    m_highlighter->color = m_matchColor;

    // A save by another program often replaces the file (write + rename), which
    // also drops it from the watcher: look again once the writer is done.
    connect(m_watcher, &QFileSystemWatcher::fileChanged, this, [this]() {
        QTimer::singleShot(150, this, &DocumentHandler::checkDisk);
    });

    m_matchTimer.setSingleShot(true);
    m_matchTimer.setInterval(150);
    connect(&m_matchTimer, &QTimer::timeout, this, [this]() {
        if (m_matchesDirty)
            updateMatches();
    });
}

DocumentHandler::~DocumentHandler() = default;

QTextDocument *DocumentHandler::textDocument() const
{
    return m_document ? m_document->textDocument() : nullptr;
}

void DocumentHandler::setDocument(QQuickTextDocument *document)
{
    if (document == m_document)
        return;

    if (QTextDocument *old = textDocument())
        old->disconnect(this);

    m_document = document;
    QTextDocument *doc = textDocument();
    m_highlighter->setDocument(doc);

    if (doc) {
        doc->setModified(false);
        connect(doc, &QTextDocument::modificationChanged, this, &DocumentHandler::modifiedChanged);
        connect(doc, &QTextDocument::blockCountChanged, this, &DocumentHandler::lineCountChanged);
        connect(doc, &QTextDocument::contentsChanged, this, [this]() {
            const bool nowEmpty = empty();
            if (nowEmpty != m_wasEmpty) {
                m_wasEmpty = nowEmpty;
                emit emptyChanged();
            }
            if (!m_search.pattern().isEmpty()) {
                m_matchesDirty = true;
                m_matchTimer.start();
            }
        });
    }

    emit documentChanged();
    emit modifiedChanged();
    emit lineCountChanged();
    emit emptyChanged();
}

void DocumentHandler::setCursorPosition(int position)
{
    if (position == m_cursorPosition)
        return;
    m_cursorPosition = position;
    emit cursorPositionChanged();
}

QString DocumentHandler::fileName() const
{
    return m_filePath.isEmpty() ? QString() : QFileInfo(m_filePath).fileName();
}

bool DocumentHandler::modified() const
{
    const QTextDocument *doc = textDocument();
    return doc && doc->isModified();
}

bool DocumentHandler::empty() const
{
    const QTextDocument *doc = textDocument();
    return !doc || doc->isEmpty();
}

int DocumentHandler::cursorLine() const
{
    const QTextDocument *doc = textDocument();
    return doc ? doc->findBlock(m_cursorPosition).blockNumber() + 1 : 1;
}

int DocumentHandler::cursorColumn() const
{
    const QTextDocument *doc = textDocument();
    return doc ? m_cursorPosition - doc->findBlock(m_cursorPosition).position() + 1 : 1;
}

int DocumentHandler::lineCount() const
{
    const QTextDocument *doc = textDocument();
    return doc ? doc->blockCount() : 1;
}

void DocumentHandler::setError(const QString &message)
{
    if (message == m_lastError)
        return;
    m_lastError = message;
    emit lastErrorChanged();
}

void DocumentHandler::setFilePath(const QString &path)
{
    if (path == m_filePath)
        return;
    m_filePath = path;
    emit filePathChanged();
}

void DocumentHandler::setDiskState(int state)
{
    if (state == m_diskState)
        return;
    m_diskState = state;
    emit diskStateChanged();
}

// ------------------------------------------------------------ encodings

QStringList DocumentHandler::availableEncodings()
{
    QStringList list = {QStringLiteral("UTF-8"), QStringLiteral("UTF-16LE"), QStringLiteral("UTF-16BE")};
    for (const char *name : {"windows-1252", "ISO-8859-1", "ISO-8859-15"}) {
        if (QStringEncoder(name).isValid())
            list << QString::fromLatin1(name);
    }
    return list;
}

void DocumentHandler::setEncoding(const QString &encoding)
{
    if (encoding == m_encoding)
        return;
    m_encoding = encoding;
    // UTF-16 is only recognised again with its byte order mark
    m_bom = encoding.startsWith(QLatin1String("UTF-16")) || encoding.startsWith(QLatin1String("UTF-32"));
    emit encodingChanged();
    // Saving now writes something else: that's a change to save
    if (QTextDocument *doc = textDocument())
        doc->setModified(true);
}

void DocumentHandler::setLineEnding(const QString &lineEnding)
{
    if (lineEnding == m_lineEnding)
        return;
    m_lineEnding = lineEnding;
    emit lineEndingChanged();
    if (QTextDocument *doc = textDocument())
        doc->setModified(true);
}

bool DocumentHandler::decode(const QByteArray &data, QString *text)
{
    struct Bom {
        QByteArray bytes;
        QStringConverter::Encoding encoding;
    };
    static const Bom boms[] = {
        {QByteArray("\xEF\xBB\xBF", 3), QStringConverter::Utf8},
        {QByteArray("\xFF\xFE\x00\x00", 4), QStringConverter::Utf32LE},
        {QByteArray("\x00\x00\xFE\xFF", 4), QStringConverter::Utf32BE},
        {QByteArray("\xFF\xFE", 2), QStringConverter::Utf16LE},
        {QByteArray("\xFE\xFF", 2), QStringConverter::Utf16BE},
    };
    for (const Bom &bom : boms) {
        if (data.startsWith(bom.bytes)) {
            QStringDecoder decoder(bom.encoding); // drops the BOM itself
            *text = decoder.decode(data);
            m_encoding = QString::fromLatin1(QStringConverter::nameForEncoding(bom.encoding));
            m_bom = true;
            return true;
        }
    }

    if (data.left(64 * 1024).contains('\0')) {
        setError(tr("This file looks like a binary file, not text."));
        return false;
    }

    m_bom = false;
    QStringDecoder utf8(QStringConverter::Utf8);
    QString decoded = utf8.decode(data);
    if (!utf8.hasError()) {
        *text = decoded;
        m_encoding = QStringLiteral("UTF-8");
        return true;
    }

    // Not UTF-8: most likely a Western single-byte file
    QStringDecoder cp1252("windows-1252");
    if (cp1252.isValid()) {
        decoded = cp1252.decode(data);
        if (!cp1252.hasError()) {
            *text = decoded;
            m_encoding = QStringLiteral("windows-1252");
            return true;
        }
    }
    *text = QString::fromLatin1(data);
    m_encoding = QStringLiteral("ISO-8859-1");
    return true;
}

// ------------------------------------------------------------ files

bool DocumentHandler::load(const QString &path)
{
    QTextDocument *doc = textDocument();
    if (!doc)
        return false;

    const QFileInfo info(path);
    QFile file(info.absoluteFilePath());
    if (info.isDir() || !file.open(QIODevice::ReadOnly)) {
        setError(tr("Could not open “%1”: %2").arg(info.fileName(),
                 info.isDir() ? tr("it is a folder") : file.errorString()));
        return false;
    }
    const QByteArray data = file.readAll();
    file.close();

    QString text;
    if (!decode(data, &text))
        return false;

    // Keep the file's line endings: edit with \n, write back what was there
    const qsizetype crlf = text.count(QLatin1String("\r\n"));
    const qsizetype cr = text.count(QLatin1Char('\r')) - crlf;
    const qsizetype lf = text.count(QLatin1Char('\n')) - crlf;
    QString eol = QStringLiteral("LF");
    if (crlf > 0 && crlf >= lf && crlf >= cr)
        eol = QStringLiteral("CRLF");
    else if (cr > lf && cr > crlf)
        eol = QStringLiteral("CR");
    if (crlf || cr) {
        text.replace(QLatin1String("\r\n"), QLatin1String("\n"));
        text.replace(QLatin1Char('\r'), QLatin1Char('\n'));
    }
    m_lineEnding = eol;

    setFilePath(info.absoluteFilePath());
    doc->setPlainText(text);
    doc->setModified(false);

    emit encodingChanged();
    emit lineEndingChanged();
    setError(QString());
    rememberDiskStamp();
    watch();
    setDiskState(DiskOk);
    updateSyntax();
    if (!m_search.pattern().isEmpty())
        updateMatches();
    return true;
}

bool DocumentHandler::reload()
{
    return !m_filePath.isEmpty() && load(m_filePath);
}

void DocumentHandler::assignPath(const QString &path)
{
    setFilePath(QFileInfo(path).absoluteFilePath());
    rememberDiskStamp();
    watch();
    updateSyntax();
}

bool DocumentHandler::save()
{
    if (m_filePath.isEmpty()) {
        setError(tr("This document has no file yet."));
        return false;
    }
    return saveAs(m_filePath);
}

bool DocumentHandler::saveAs(const QString &path)
{
    QTextDocument *doc = textDocument();
    if (!doc || path.isEmpty())
        return false;

    QFileInfo info(path);
    // Write through a link, not over it
    const QString target = info.isSymLink() && !info.symLinkTarget().isEmpty()
        ? info.symLinkTarget() : info.absoluteFilePath();
    const QString shown = info.fileName();

    QString text = doc->toRawText();
    for (QChar &c : text) {
        if (c == QChar::ParagraphSeparator || c == QChar::LineSeparator)
            c = QLatin1Char('\n');
    }
    if (m_lineEnding == QLatin1String("CRLF"))
        text.replace(QLatin1Char('\n'), QLatin1String("\r\n"));
    else if (m_lineEnding == QLatin1String("CR"))
        text.replace(QLatin1Char('\n'), QLatin1Char('\r'));

    const QByteArray encName = m_encoding.toLatin1();
    QStringEncoder encoder(encName.constData(),
                           m_bom ? QStringConverter::Flag::WriteBom : QStringConverter::Flag::Default);
    if (!encoder.isValid()) {
        setError(tr("The encoding %1 is not supported.").arg(m_encoding));
        return false;
    }
    const QByteArray data = encoder.encode(text);
    if (encoder.hasError()) {
        setError(tr("Some characters can't be written as %1. Choose UTF-8 in the status bar and save again.")
                 .arg(m_encoding));
        return false;
    }

    const QFileInfo targetInfo(target);
    const bool existed = targetInfo.exists();
    const QFileDevice::Permissions permissions = existed ? targetInfo.permissions() : QFileDevice::Permissions();

    // Written to a temporary file and renamed over the old one: a failed save
    // (full disk, crash) never leaves a half-written file behind
    QSaveFile out(target);
    // Folder not writable but the file is (e.g. a file the user may edit in a
    // system folder): write in place instead
    out.setDirectWriteFallback(true);
    if (!out.open(QIODevice::WriteOnly)) {
        setError(tr("Could not save “%1”: %2").arg(shown, out.errorString()));
        return false;
    }
    if (out.write(data) != data.size()) {
        const QString why = out.errorString();
        out.cancelWriting();
        setError(tr("Could not save “%1”: %2").arg(shown, why));
        return false;
    }
    if (!out.commit()) {
        setError(tr("Could not save “%1”: %2").arg(shown, out.errorString()));
        return false;
    }
    if (existed && QFile::permissions(target) != permissions)
        QFile::setPermissions(target, permissions);

    doc->setModified(false);
    setError(QString());
    const bool renamed = info.absoluteFilePath() != m_filePath;
    setFilePath(info.absoluteFilePath());
    rememberDiskStamp();
    watch();
    setDiskState(DiskOk);
    if (renamed)
        updateSyntax();
    emit saved(m_filePath);
    return true;
}

void DocumentHandler::rememberDiskStamp()
{
    const QFileInfo info(m_filePath);
    if (!m_filePath.isEmpty() && info.exists()) {
        m_diskModified = info.lastModified();
        m_diskSize = info.size();
    } else {
        m_diskModified = QDateTime();
        m_diskSize = -1;
    }
}

void DocumentHandler::watch()
{
    if (!m_watcher->files().isEmpty())
        m_watcher->removePaths(m_watcher->files());
    if (!m_filePath.isEmpty() && QFileInfo::exists(m_filePath))
        m_watcher->addPath(m_filePath);
}

void DocumentHandler::checkDisk()
{
    if (m_filePath.isEmpty())
        return;

    const QFileInfo info(m_filePath);
    if (!info.exists()) {
        // Only a file we read or wrote can go missing
        if (m_diskSize >= 0)
            setDiskState(DiskDeleted);
        return;
    }
    if (m_diskSize < 0 || info.lastModified() != m_diskModified || info.size() != m_diskSize)
        setDiskState(DiskChanged);
    watch();
}

void DocumentHandler::ignoreDiskChange()
{
    rememberDiskStamp();
    watch();
    setDiskState(DiskOk);
}

// ------------------------------------------------------------ syntax

void DocumentHandler::setHighlightSyntax(bool on)
{
    if (on == m_highlightSyntax)
        return;
    m_highlightSyntax = on;
    emit highlightSyntaxChanged();
    updateSyntax();
}

void DocumentHandler::setDarkTheme(bool dark)
{
    if (dark == m_darkTheme)
        return;
    m_darkTheme = dark;
    emit darkThemeChanged();
    updateSyntax();
}

void DocumentHandler::updateSyntax()
{
    KSyntaxHighlighting::Definition def;
    if (m_highlightSyntax && !m_filePath.isEmpty()) {
        def = repository().definitionForFileName(m_filePath);
        if (!def.isValid() && QFileInfo::exists(m_filePath)) {
            // No known extension: try the content (scripts with a #! line...)
            const QString mime = QMimeDatabase().mimeTypeForFile(m_filePath).name();
            if (mime != QLatin1String("text/plain"))
                def = repository().definitionForMimeType(mime);
        }
    }

    const QString name = def.isValid() ? def.translatedName() : QString();
    const bool changed = def != m_highlighter->definition();
    m_highlighter->setTheme(repository().defaultTheme(m_darkTheme ? KSyntaxHighlighting::Repository::DarkTheme
                                                                   : KSyntaxHighlighting::Repository::LightTheme));
    if (changed)
        m_highlighter->setDefinition(def);
    if (def.isValid())
        m_highlighter->rehighlight();

    if (name != m_syntaxName) {
        m_syntaxName = name;
        emit syntaxNameChanged();
    }
}

// ------------------------------------------------------------ search

void DocumentHandler::setMatchColor(const QColor &color)
{
    if (color == m_matchColor)
        return;
    m_matchColor = color;
    m_highlighter->color = color;
    if (!m_search.pattern().isEmpty())
        m_highlighter->rehighlight();
    emit matchColorChanged();
}

int DocumentHandler::matchCount() const
{
    return m_matches.size();
}

void DocumentHandler::setSearch(const QString &query, bool caseSensitive, bool wholeWords)
{
    QString pattern;
    if (!query.isEmpty()) {
        pattern = QRegularExpression::escape(query);
        if (wholeWords)
            pattern = QStringLiteral("(?<!\\w)") + pattern + QStringLiteral("(?!\\w)");
    }
    QRegularExpression::PatternOptions options = QRegularExpression::UseUnicodePropertiesOption;
    if (!caseSensitive)
        options |= QRegularExpression::CaseInsensitiveOption;
    const QRegularExpression re(pattern, options);
    if (re == m_search)
        return;

    m_search = re;
    m_highlighter->pattern = re;
    m_highlighter->rehighlight();
    m_currentMatch = 0;
    updateMatches();
}

void DocumentHandler::updateMatches()
{
    m_matchTimer.stop();
    m_matchesDirty = false;
    m_matches.clear();

    QTextDocument *doc = textDocument();
    if (doc && !m_search.pattern().isEmpty() && m_search.isValid()) {
        for (QTextBlock block = doc->begin(); block.isValid() && m_matches.size() < MaxMatches; block = block.next()) {
            auto it = m_search.globalMatch(block.text());
            while (it.hasNext() && m_matches.size() < MaxMatches) {
                const auto m = it.next();
                if (m.capturedLength() > 0)
                    m_matches.append({block.position() + int(m.capturedStart()), int(m.capturedLength())});
            }
        }
    }
    if (m_currentMatch > m_matches.size())
        m_currentMatch = 0;
    emit matchesChanged();
}

int DocumentHandler::matchIndexAt(int start, int end) const
{
    const auto it = std::lower_bound(m_matches.cbegin(), m_matches.cend(), start,
                                     [](const Match &m, int pos) { return m.start < pos; });
    if (it != m_matches.cend() && it->start == start && it->start + it->length == end)
        return int(it - m_matches.cbegin());
    return -1;
}

QVariantMap DocumentHandler::findNext(int selectionStart, int selectionEnd, bool forward)
{
    if (m_search.pattern().isEmpty())
        return {};
    if (m_matchesDirty)
        updateMatches();
    if (m_matches.isEmpty()) {
        m_currentMatch = 0;
        emit matchesChanged();
        return {};
    }

    const int lo = std::min(selectionStart, selectionEnd);
    const int hi = std::max(selectionStart, selectionEnd);
    qsizetype index;
    if (forward) {
        // A match right at the cursor counts; past a selected match, the next one
        const int from = lo == hi ? lo : (matchIndexAt(lo, hi) >= 0 ? hi : lo + 1);
        const auto it = std::lower_bound(m_matches.cbegin(), m_matches.cend(), from,
                                         [](const Match &m, int pos) { return m.start < pos; });
        index = it == m_matches.cend() ? 0 : it - m_matches.cbegin();
    } else {
        const auto it = std::lower_bound(m_matches.cbegin(), m_matches.cend(), lo,
                                         [](const Match &m, int pos) { return m.start < pos; });
        index = it == m_matches.cbegin() ? m_matches.size() - 1 : (it - m_matches.cbegin()) - 1;
    }

    const Match &m = m_matches.at(index);
    m_currentMatch = int(index) + 1;
    emit matchesChanged();
    return {{QStringLiteral("start"), m.start}, {QStringLiteral("end"), m.start + m.length}};
}

QVariantMap DocumentHandler::replace(int selectionStart, int selectionEnd, const QString &with)
{
    QTextDocument *doc = textDocument();
    if (!doc || m_search.pattern().isEmpty())
        return {};
    if (m_matchesDirty)
        updateMatches();

    const int lo = std::min(selectionStart, selectionEnd);
    const int hi = std::max(selectionStart, selectionEnd);
    if (matchIndexAt(lo, hi) < 0) // nothing selected yet: go to the next match first
        return findNext(lo, lo, true);

    QTextCursor cursor(doc);
    cursor.setPosition(lo);
    cursor.setPosition(hi, QTextCursor::KeepAnchor);
    cursor.insertText(with);
    updateMatches();
    const int after = lo + int(with.size());
    return findNext(after, after, true);
}

int DocumentHandler::replaceAll(const QString &with)
{
    QTextDocument *doc = textDocument();
    if (!doc || m_search.pattern().isEmpty())
        return 0;
    updateMatches();
    if (m_matches.isEmpty())
        return 0;

    // One edit block: a single undo brings everything back
    QTextCursor cursor(doc);
    cursor.beginEditBlock();
    for (qsizetype i = m_matches.size() - 1; i >= 0; --i) {
        cursor.setPosition(m_matches.at(i).start);
        cursor.setPosition(m_matches.at(i).start + m_matches.at(i).length, QTextCursor::KeepAnchor);
        cursor.insertText(with);
    }
    cursor.endEditBlock();

    const int count = int(m_matches.size());
    m_currentMatch = 0;
    updateMatches();
    return count;
}

int DocumentHandler::positionOfLine(int line) const
{
    const QTextDocument *doc = textDocument();
    if (!doc)
        return 0;
    const int number = std::clamp(line, 1, doc->blockCount()) - 1;
    return doc->findBlockByNumber(number).position();
}
