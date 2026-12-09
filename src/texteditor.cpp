#include "texteditor.h"

#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>

FileHelper::FileHelper(QObject *parent)
    : QObject(parent)
{
}

QString FileHelper::toLocalFile(const QUrl &url) const
{
    const QString path = url.isLocalFile() ? url.toLocalFile() : url.toString();
    return path.isEmpty() ? QString() : QFileInfo(path).absoluteFilePath();
}

QUrl FileHelper::toUrl(const QString &path) const
{
    return QUrl::fromLocalFile(path);
}

bool FileHelper::exists(const QString &path) const
{
    return !path.isEmpty() && QFileInfo::exists(path);
}

QUrl FileHelper::folderOf(const QString &path) const
{
    return QUrl::fromLocalFile(QFileInfo(path).absolutePath());
}

QUrl FileHelper::defaultFolder() const
{
    const QString docs = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
    if (!docs.isEmpty() && QFileInfo(docs).isDir())
        return QUrl::fromLocalFile(docs);
    return QUrl::fromLocalFile(QDir::homePath());
}

QString FileHelper::displayPath(const QString &path) const
{
    const QString home = QDir::homePath();
    if (path == home)
        return QStringLiteral("~");
    if (path.startsWith(home + QLatin1Char('/')))
        return QLatin1Char('~') + path.mid(home.size());
    return path;
}
