/*
 * Copyright (C) 2026 Lingmo OS Team.
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * any later version.
 */

#include "linenumberarea.h"

#include <QAbstractTextDocumentLayout>
#include <QFontMetricsF>
#include <QPainter>
#include <QTextBlock>
#include <QTextDocument>
#include <QTextLayout>

#include <cmath>

LineNumberArea::LineNumberArea(QQuickItem *parent)
    : QQuickPaintedItem(parent)
{
    setAntialiasing(true);
}

void LineNumberArea::setDocument(QQuickTextDocument *document)
{
    if (document == m_document)
        return;
    if (m_document && m_document->textDocument()) {
        m_document->textDocument()->disconnect(this);
        if (auto *layout = m_document->textDocument()->documentLayout())
            layout->disconnect(this);
    }
    m_document = document;
    if (QTextDocument *doc = m_document ? m_document->textDocument() : nullptr) {
        connect(doc, &QTextDocument::contentsChanged, this, [this]() { update(); });
        connect(doc, &QTextDocument::blockCountChanged, this, &LineNumberArea::updateWidth);
        if (auto *layout = doc->documentLayout()) {
            connect(layout, &QAbstractTextDocumentLayout::documentSizeChanged, this, [this]() { update(); });
            connect(layout, &QAbstractTextDocumentLayout::update, this, [this]() { update(); });
        }
    }
    updateWidth();
    update();
    emit documentChanged();
}

void LineNumberArea::setContentY(qreal y)
{
    if (qFuzzyCompare(y, m_contentY))
        return;
    m_contentY = y;
    update();
    emit contentYChanged();
}

void LineNumberArea::setTopPadding(qreal padding)
{
    if (qFuzzyCompare(padding, m_topPadding))
        return;
    m_topPadding = padding;
    update();
    emit topPaddingChanged();
}

void LineNumberArea::setCurrentLine(int line)
{
    if (line == m_currentLine)
        return;
    m_currentLine = line;
    update();
    emit currentLineChanged();
}

void LineNumberArea::setFont(const QFont &font)
{
    if (font == m_font)
        return;
    m_font = font;
    m_digits = 0;
    updateWidth();
    update();
    emit fontChanged();
}

void LineNumberArea::setColor(const QColor &color)
{
    if (color == m_color)
        return;
    m_color = color;
    update();
    emit colorChanged();
}

void LineNumberArea::setCurrentColor(const QColor &color)
{
    if (color == m_currentColor)
        return;
    m_currentColor = color;
    update();
    emit currentColorChanged();
}

void LineNumberArea::updateWidth()
{
    const QTextDocument *doc = m_document ? m_document->textDocument() : nullptr;
    const int lines = doc ? doc->blockCount() : 1;
    // At least 3 digits, so the gutter doesn't jump at line 10 and 100
    const int digits = std::max(3, int(std::log10(std::max(1, lines))) + 1);
    if (digits == m_digits)
        return;
    m_digits = digits;
    const QFontMetricsF fm(m_font);
    setImplicitWidth(std::ceil(fm.horizontalAdvance(QLatin1Char('9')) * digits + fm.height()));
}

void LineNumberArea::paint(QPainter *painter)
{
    QTextDocument *doc = m_document ? m_document->textDocument() : nullptr;
    if (!doc)
        return;
    QAbstractTextDocumentLayout *layout = doc->documentLayout();
    if (!layout)
        return;

    painter->setFont(m_font);
    const qreal right = width() - QFontMetricsF(m_font).height() / 2;

    // First block in view, found through the layout instead of walking from line 1
    const qreal top = m_contentY - m_topPadding;
    int position = layout->hitTest(QPointF(1, std::max<qreal>(0, top)), Qt::FuzzyHit);
    QTextBlock block = doc->findBlock(std::max(0, position));
    if (block.previous().isValid())
        block = block.previous();

    for (; block.isValid(); block = block.next()) {
        const QRectF rect = layout->blockBoundingRect(block);
        const qreal y = rect.top() - top;
        if (y > height())
            break;
        if (!block.isVisible() || y + rect.height() < 0)
            continue;

        qreal lineTop = 0;
        qreal lineHeight = rect.height();
        if (const QTextLayout *tl = block.layout(); tl && tl->lineCount() > 0) {
            lineTop = tl->lineAt(0).y();
            lineHeight = tl->lineAt(0).height();
        }
        const int number = block.blockNumber() + 1;
        painter->setPen(number == m_currentLine ? m_currentColor : m_color);
        painter->drawText(QRectF(0, y + lineTop, right, lineHeight),
                          Qt::AlignRight | Qt::AlignVCenter, QString::number(number));
    }
}
