import 'package:flutter/painting.dart';

import 'models.dart';

sealed class PageItem {
  const PageItem();
}

class LineItem extends PageItem {
  final List<Run> runs;

  /// Part of the article title, drawn in [Paginator.titleStyle].
  final bool heading;
  const LineItem(this.runs, {this.heading = false});
}

class ImageItem extends PageItem {
  final String url;
  final int lines;
  const ImageItem(this.url, this.lines);
}

/// Splits blocks into fixed pages of whole lines. Every page holds exactly
/// [linesPerPage] line slots, so page count and page turns are exact.
class Paginator {
  Paginator({
    required this.width,
    required this.lineHeight,
    required this.linesPerPage,
    required this.textStyle,
    this.linkStyle,
    this.title = '',
    this.titleStyle,
  });

  final double width;
  final double lineHeight;
  final int linesPerPage;
  final TextStyle textStyle;

  /// Style merged into link runs. Measured here so a wider link face (bold
  /// Dotum in the reader) cannot push a line past [width].
  final TextStyle? linkStyle;

  /// Article title, placed at the top of page 1 only, then one blank line.
  /// Each title line takes one line slot, so [titleStyle] must fit [lineHeight].
  final String title;
  final TextStyle? titleStyle;

  /// Images take this many lines, or a full page if the page is shorter.
  static const imageLines = 8;

  StrutStyle get _strut => StrutStyle(
        fontSize: textStyle.fontSize,
        height: lineHeight / textStyle.fontSize!,
        forceStrutHeight: true,
        fontFamily: textStyle.fontFamily,
      );

  Future<List<List<PageItem>>> paginate(List<Block> blocks) async {
    final pages = <List<PageItem>>[];
    var page = <PageItem>[];
    var used = 0;

    void add(PageItem item, int slots) {
      if (used + slots > linesPerPage && page.isNotEmpty) {
        pages.add(page);
        page = [];
        used = 0;
      }
      page.add(item);
      used += slots;
    }

    if (title.trim().isNotEmpty) {
      for (final line in _layoutPara(ParaBlock([Run(title.trim())]), style: textStyle.merge(titleStyle))) {
        add(LineItem(line.runs, heading: true), 1);
      }
      add(const LineItem([]), 1);
    }

    var n = 0;
    for (final block in blocks) {
      switch (block) {
        case ImageBlock b:
          final lines = imageLines < linesPerPage ? imageLines : linesPerPage;
          add(ImageItem(b.url, lines), lines);
        case ParaBlock b:
          for (final line in _layoutPara(b)) {
            add(line, 1);
          }
      }
      // Yield so a huge TXT file does not freeze the UI.
      if (++n % 200 == 0) await Future<void>.delayed(Duration.zero);
    }
    if (page.isNotEmpty || pages.isEmpty) pages.add(page);
    return pages;
  }

  List<LineItem> _layoutPara(ParaBlock para, {TextStyle? style}) {
    final full = para.runs.map((r) => r.text).join();
    if (full.isEmpty) return const [LineItem([])];

    final painter = TextPainter(
      text: TextSpan(style: style ?? textStyle, children: [
        for (final r in para.runs) TextSpan(text: r.text, style: r.href == null ? null : linkStyle),
      ]),
      textDirection: TextDirection.ltr,
      strutStyle: _strut,
    )..layout(maxWidth: width);
    final lineCount = painter.computeLineMetrics().length;

    final lines = <LineItem>[];
    var cursor = 0;
    for (var i = 0; i < lineCount; i++) {
      final pos = painter.getPositionForOffset(Offset(1, (i + 0.5) * lineHeight));
      final range = painter.getLineBoundary(pos);
      // Lines are consecutive; use the previous end so no character is lost.
      final start = cursor;
      final end = i == lineCount - 1 ? full.length : range.end.clamp(start, full.length);
      cursor = end;
      lines.add(LineItem(_slice(para.runs, start, end)));
    }
    painter.dispose();
    return lines;
  }

  /// Runs covering [start, end) of the paragraph text, newlines removed.
  static List<Run> _slice(List<Run> runs, int start, int end) {
    final out = <Run>[];
    var offset = 0;
    for (final r in runs) {
      final rs = offset, re = offset + r.text.length;
      offset = re;
      if (re <= start) continue;
      if (rs >= end) break;
      final text = r.text.substring((start - rs).clamp(0, r.text.length), (end - rs).clamp(0, r.text.length));
      final clean = text.replaceAll('\n', '');
      if (clean.isNotEmpty) out.add(Run(clean, r.href));
    }
    return out;
  }

  /// Plain TXT content as paragraphs, one per source line.
  static List<Block> fromText(String content) => [
        for (final line in content.replaceAll('\r\n', '\n').split('\n')) ParaBlock([Run(line)]),
      ];
}
