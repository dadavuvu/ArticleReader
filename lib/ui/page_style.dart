import 'package:flutter/material.dart';

import 'theme.dart';

/// Reader page geometry and type for an [area], from the 본문 스타일 settings.
/// The reader and its settings preview both use this, so the preview is exact.
/// Compared by value: a change repaginates.
@immutable
class PageStyle {
  const PageStyle._(this.area, this.padding, this.font, this.lineHeight, this.letterSpacing, this.sans, this.bold);

  /// [screenHeight] sets the type size, [area] (the page) the margins.
  factory PageStyle.current(Size area, double screenHeight) {
    // Book margins: wide sides, a deeper foot that also holds the page
    // number. Proportional, so phones and large e-ink panels both look set.
    // 여백 scales them; the foot never gets too short for the page number.
    final mv = readerMarginV.value;
    final side = ((area.width * 0.09).clamp(24.0, 72.0) * readerMargin.value).roundToDouble();
    final top = ((area.height * 0.05).clamp(24.0, 64.0) * mv).roundToDouble();
    final foot = ((area.height * 0.06).clamp(32.0, 72.0) * mv).clamp(32.0, double.infinity).roundToDouble();
    // Text size 1.0: the font of 30 lines per screen height at the legacy
    // spacing (1.55). 줄 간격 then sets the line height from the font. Half
    // steps, so each 5% step of 글자 크기 shows.
    final font = (screenHeight / 30 / 1.55 * textScale.value * 2).floorToDouble() / 2;
    return PageStyle._(
      area,
      EdgeInsets.fromLTRB(side, top, side, foot),
      font,
      (font * lineSpacing.value).floorToDouble(),
      font * readerLetterSpacing.value,
      sansReading.value,
      boldReading.value,
    );
  }

  final Size area;
  final EdgeInsets padding;
  final double font, lineHeight, letterSpacing;
  final bool sans, bold;

  double get width => area.width - padding.horizontal;
  double get height => area.height - padding.vertical;
  String get _family => sans ? Eink.uiFont : Eink.readingFont;

  /// The exact style lines are drawn with, also given to the Paginator.
  /// Text widgets merge in the Scaffold's DefaultTextStyle (bodyMedium, which
  /// has letter spacing), so measuring a bare style would overfill lines and
  /// clip their last character. The caller's context may be above the
  /// Scaffold, hence the theme lookup instead of DefaultTextStyle.of.
  TextStyle body(BuildContext context) => Theme.of(context).textTheme.bodyMedium!.merge(TextStyle(
        fontSize: font,
        fontFamily: _family,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        letterSpacing: letterSpacing,
        color: Theme.of(context).colorScheme.onSurface,
      ));

  /// Title on page 1: the body face, a step larger. It must stay within the
  /// line height, since each title line takes one line slot.
  TextStyle get title => TextStyle(fontSize: (font * 1.3).clamp(font, lineHeight).floorToDouble(), height: 1);

  StrutStyle get strut =>
      StrutStyle(fontSize: font, height: lineHeight / font, forceStrutHeight: true, fontFamily: _family);

  @override
  bool operator ==(Object other) =>
      other is PageStyle &&
      other.area == area &&
      other.padding == padding &&
      other.font == font &&
      other.lineHeight == lineHeight &&
      other.letterSpacing == letterSpacing &&
      other.sans == sans &&
      other.bold == bold;

  @override
  int get hashCode => Object.hash(area, padding, font, lineHeight, letterSpacing, sans, bold);
}
