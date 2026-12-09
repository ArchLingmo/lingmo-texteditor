#ifndef TEXTEDITOR_H
#define TEXTEDITOR_H

#include <QObject>
#include <QUrl>

// Path helpers for the QML side
class FileHelper : public QObject
{
    Q_OBJECT

public:
    explicit FileHelper(QObject *parent = nullptr);

    // Local path for a file:// url (or a path), made absolute
    Q_INVOKABLE QString toLocalFile(const QUrl &url) const;
    Q_INVOKABLE QUrl toUrl(const QString &path) const;
    Q_INVOKABLE bool exists(const QString &path) const;
    // Folder of path as a url (for file dialogs)
    Q_INVOKABLE QUrl folderOf(const QString &path) const;
    // Documents if it exists, else home
    Q_INVOKABLE QUrl defaultFolder() const;
    // path with the home folder shown as ~
    Q_INVOKABLE QString displayPath(const QString &path) const;
};

#endif // TEXTEDITOR_H
