/*
 * Copyright (C) 2023 Lingmo OS Team
 *
 * Author:     Lingmo OS Team <lingmoos@foxmail.com>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

#include <QApplication>
#include <QCommandLineParser>
#include <QDir>
#include <QFileInfo>
#include <QFontDatabase>
#include <QFontInfo>
#include <QIcon>
#include <QLibraryInfo>
#include <QLocale>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickImageProvider>
#include <QStandardPaths>
#include <QTranslator>

#include "documenthandler.h"
#include "linenumberarea.h"
#include "texteditor.h"

// Serves "image://icontheme/<name>" from the current icon theme
// (used by the About dialog icon).
class IconThemeImageProvider : public QQuickImageProvider
{
public:
    IconThemeImageProvider() : QQuickImageProvider(QQuickImageProvider::Pixmap) {}

    QPixmap requestPixmap(const QString &id, QSize *realSize, const QSize &requestedSize) override
    {
        const QSize size = requestedSize.isValid() ? requestedSize : QSize(64, 64);
        if (realSize)
            *realSize = size;

        QIcon icon = QIcon::fromTheme(id);
        if (icon.isNull())
            icon = QIcon::fromTheme(QStringLiteral("accessories-text-editor"));
        return icon.pixmap(size);
    }
};

// Returns a monospace font family, falling back to the first installed
// fixed-pitch family when the platform's fixed font does not resolve to one.
static QString monospaceFamily()
{
    const QFont fixed = QFontDatabase::systemFont(QFontDatabase::FixedFont);
    if (QFontInfo(fixed).fixedPitch())
        return fixed.family();

    const QStringList preferred = {
        QStringLiteral("Noto Sans Mono"), QStringLiteral("Noto Mono"),
        QStringLiteral("DejaVu Sans Mono"), QStringLiteral("Liberation Mono"),
        QStringLiteral("Hack"), QStringLiteral("JetBrains Mono"), QStringLiteral("Roboto Mono"),
    };
    const QStringList families = QFontDatabase::families();
    for (const QString &family : preferred) {
        if (families.contains(family))
            return family;
    }
    for (const QString &family : families) {
        if (QFontDatabase::isFixedPitch(family) && !QFontDatabase::isPrivateFamily(family))
            return family;
    }
    return fixed.family();
}

// The app's .qm for the current locale: XDG data dirs first (so a staged or
// /usr/local build finds its own), then the install prefix
static void installTranslations(QApplication &app)
{
    const QString name = QLocale().name();
    QString qm = QStandardPaths::locate(QStandardPaths::GenericDataLocation,
                                        QStringLiteral("lingmo-texteditor/translations/%1.qm").arg(name));
    if (qm.isEmpty())
        qm = QStringLiteral("/usr/share/lingmo-texteditor/translations/%1.qm").arg(name);

    auto *translator = new QTranslator(&app);
    if (translator->load(qm))
        QApplication::installTranslator(translator);
    else
        delete translator;

    // Qt's own strings (file dialog, text field menus)
    auto *qt = new QTranslator(&app);
    if (qt->load(QLocale(), QStringLiteral("qt"), QStringLiteral("_"),
                 QLibraryInfo::path(QLibraryInfo::TranslationsPath)))
        QApplication::installTranslator(qt);
    else
        delete qt;
}

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("Lingmo"));
    app.setApplicationName(QStringLiteral("lingmo-texteditor"));
    // Wayland app id: matches the .desktop file (icon and name in the dock)
    app.setDesktopFileName(QStringLiteral("lingmo-texteditor"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("lingmo-texteditor")));

    installTranslations(app);

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("A text editor specifically designed for Lingmo OS."));
    parser.addHelpOption();
    parser.addPositionalArgument(QStringLiteral("files"), QStringLiteral("Files to open"), QStringLiteral("[FILE...]"));
    parser.process(app);

    qmlRegisterType<DocumentHandler>("Lingmo.TextEditor", 1, 0, "DocumentHandler");
    qmlRegisterType<LineNumberArea>("Lingmo.TextEditor", 1, 0, "LineNumberArea");

    FileHelper fileHelper;

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("icontheme"), new IconThemeImageProvider);
    engine.rootContext()->setContextProperty(QStringLiteral("monospaceFamily"), monospaceFamily());
    engine.rootContext()->setContextProperty(QStringLiteral("defaultFontSize"),
                                             QFontDatabase::systemFont(QFontDatabase::FixedFont).pointSizeF() > 0
                                                 ? QFontDatabase::systemFont(QFontDatabase::FixedFont).pointSizeF()
                                                 : 11.0);
    engine.rootContext()->setContextProperty(QStringLiteral("fileHelper"), &fileHelper);
    engine.rootContext()->setContextProperty(QStringLiteral("availableEncodings"),
                                             DocumentHandler::availableEncodings());

    const QUrl url(QStringLiteral("qrc:/qml/main.qml"));
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                     &app, []() { QCoreApplication::exit(-1); }, Qt::QueuedConnection);
    engine.load(url);
    if (engine.rootObjects().isEmpty())
        return -1;

    // Files from the command line ("Open with" from the file manager). A path
    // that doesn't exist yet opens an empty document saved to it.
    QStringList files;
    for (const QString &arg : parser.positionalArguments()) {
        const QUrl asUrl(arg);
        const QString path = asUrl.isLocalFile() ? asUrl.toLocalFile() : arg;
        const QString absolute = QFileInfo(path).absoluteFilePath();
        if (!files.contains(absolute))
            files << absolute;
    }
    QMetaObject::invokeMethod(engine.rootObjects().first(), "openFiles",
                              Q_ARG(QVariant, QVariant(files)));

    return app.exec();
}
