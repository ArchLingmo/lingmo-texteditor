/*
 * Copyright (C) 2026 Lingmo OS Team.
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * any later version.
 */

#ifndef LINENUMBERAREA_H
#define LINENUMBERAREA_H

#include <QColor>
#include <QFont>
#include <QPointer>
#include <QQuickPaintedItem>
#include <QQuickTextDocument>

// Gutter with the line numbers of a TextArea's document. Paints only the
// lines in view, each at the height of its first visual row, so it follows
// word wrap and long files.
class LineNumberArea : public QQuickPaintedItem
{
    Q_OBJECT
    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    // Flickable.contentY of the editor and the TextArea's top padding
    Q_PROPERTY(qreal contentY READ contentY WRITE setContentY NOTIFY contentYChanged)
    Q_PROPERTY(qreal topPadding READ topPadding WRITE setTopPadding NOTIFY topPaddingChanged)
    // 1-based line of the cursor (drawn in currentColor)
    Q_PROPERTY(int currentLine READ currentLine WRITE setCurrentLine NOTIFY currentLineChanged)
    Q_PROPERTY(QFont font READ font WRITE setFont NOTIFY fontChanged)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY colorChanged)
    Q_PROPERTY(QColor currentColor READ currentColor WRITE setCurrentColor NOTIFY currentColorChanged)

public:
    explicit LineNumberArea(QQuickItem *parent = nullptr);

    QQuickTextDocument *document() const { return m_document; }
    void setDocument(QQuickTextDocument *document);
    qreal contentY() const { return m_contentY; }
    void setContentY(qreal y);
    qreal topPadding() const { return m_topPadding; }
    void setTopPadding(qreal padding);
    int currentLine() const { return m_currentLine; }
    void setCurrentLine(int line);
    QFont font() const { return m_font; }
    void setFont(const QFont &font);
    QColor color() const { return m_color; }
    void setColor(const QColor &color);
    QColor currentColor() const { return m_currentColor; }
    void setCurrentColor(const QColor &color);

    void paint(QPainter *painter) override;

signals:
    void documentChanged();
    void contentYChanged();
    void topPaddingChanged();
    void currentLineChanged();
    void fontChanged();
    void colorChanged();
    void currentColorChanged();

private:
    void updateWidth();

    QPointer<QQuickTextDocument> m_document;
    qreal m_contentY = 0;
    qreal m_topPadding = 0;
    int m_currentLine = 1;
    QFont m_font;
    QColor m_color = Qt::gray;
    QColor m_currentColor = Qt::black;
    int m_digits = 0;
};

#endif // LINENUMBERAREA_H
