import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/models.dart';
import '../core/net.dart';
import '../core/paginator.dart';
import '../core/sites.dart';
import '../core/store.dart';
import 'nav_bar.dart';
import 'theme.dart';

/// Book-style reader: the article is split into fixed pages of whole lines.
/// Tap the left half for the previous page, the right half for the next one;
/// hold to repeat. Nothing animates.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.site, required this.id, this.articleNo});
  final Site site;
  final String id;

  /// Null for a TXT file, where [id] is the text id.
  final String? articleNo;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  static const _holdRepeat = Duration(milliseconds: 300);

  /// How long the page number stays after a turn. It appears and disappears
  /// in one frame each (legacy #page-indicator), never fading.
  static const _indicatorTime = Duration(milliseconds: 1500);

  Article? _article;
  String? _error;
  var _loadGeneration = 0;

  List<List<PageItem>> _pages = const [];
  ({double w, double h, double font})? _layoutKey;
  var _page = 0;
  var _paginating = false;

  Timer? _hold;
  Timer? _indicatorTimer;
  var _showIndicator = false;
  final _recognizers = <TapGestureRecognizer>[];

  bool get _isText => widget.site == Site.text;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _hold?.cancel();
    _indicatorTimer?.cancel();
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    setState(() {
      _error = null;
      _article = null;
      _layoutKey = null;
      _pages = const [];
    });
    final store = Store.instance;
    try {
      final Article article;
      if (_isText) {
        final text = await store.readText(widget.id);
        final title = store.recent.where((i) => i.site == Site.text && i.id == widget.id).map((i) => i.title).firstOrNull;
        article = Article(title ?? '', '', '', Paginator.fromText(text));
      } else {
        article = await Sources.article(widget.site, widget.id, widget.articleNo!);
      }
      if (!mounted || generation != _loadGeneration) return;

      final item = _isText
          ? Item(site: Site.text, id: widget.id, title: article.title)
          : Item(
              site: widget.site,
              id: widget.id,
              articleNo: widget.articleNo,
              title: article.title,
              author: article.author,
              thumbnail: article.thumbnail,
            );
      await store.addRecent(item);
      if (!_isText) await store.markVisited(widget.site, widget.id, widget.articleNo!);
      _page = store.pageOf(widget.site, widget.id, widget.articleNo ?? widget.id);
      if (mounted) setState(() => _article = article);
    } catch (e) {
      if (mounted && generation == _loadGeneration) setState(() => _error = e.toString());
    }
  }

  Future<void> _paginate(double w, double h, double font, double lineHeight) async {
    if (_paginating) return;
    final article = _article!;
    final key = (w: w, h: h, font: font);
    _paginating = true;
    final previousRatio = _pages.length > 1 ? _page / (_pages.length - 1) : null;
    final pages = await Paginator(
      width: w,
      lineHeight: lineHeight,
      linesPerPage: (h / lineHeight).floor().clamp(1, 1000),
      textStyle: _bodyStyle(font),
      linkStyle: _linkFace,
      // For TXT files this is the file name.
      title: article.title,
      titleStyle: _titleFace(font),
    ).paginate(article.blocks);
    _paginating = false;
    if (!mounted || _article != article) return;
    setState(() {
      // Keep the reading position when the screen size changed.
      _page = previousRatio == null ? _page : (previousRatio * (pages.length - 1)).round();
      _page = _page.clamp(0, pages.length - 1);
      _pages = pages;
      _layoutKey = key;
    });
  }

  void _turn(int delta) {
    final next = (_page + delta).clamp(0, _pages.length - 1);
    if (next == _page) return;
    setState(() {
      _page = next;
      _showIndicator = true;
    });
    _indicatorTimer?.cancel();
    _indicatorTimer = Timer(_indicatorTime, () {
      if (mounted) setState(() => _showIndicator = false);
    });
    Store.instance.savePage(widget.site, widget.id, widget.articleNo ?? widget.id, next);
  }

  /// Key of a link in the visited set: the in-app article key for DC and
  /// Arca articles, the raw URL for anything else (legacy format).
  static String _linkKey(String href) {
    final t = Sources.parseLink(href);
    return t == null ? href : Store.visitKey(t.site, t.id, t.articleNo);
  }

  Future<void> _openLink(String href) async {
    final target = Sources.parseLink(href);
    // Marked before opening, so the link shows as visited on return.
    await Store.instance.markVisitedKey(_linkKey(href));
    if (!mounted) return;
    if (target != null) {
      await pushPlain<void>(context, ReaderScreen(site: target.site, id: target.id, articleNo: target.articleNo));
    } else {
      await launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: Eink.themeKey(context),
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Expanded(child: _content()),
          NavBar(onRefresh: _load),
        ]),
      ),
    );
  }

  Widget _content() {
    if (_error != null) return ErrorBox(_error!, onRetry: _load);
    if (_article == null) return const Message('불러오는 중...');

    return LayoutBuilder(builder: (context, c) {
      // Book margins: wide sides, a deeper foot that also holds the page
      // number. Proportional, so phones and large e-ink panels both look set.
      final side = (c.maxWidth * 0.09).clamp(24.0, 72.0).roundToDouble();
      final top = (c.maxHeight * 0.05).clamp(24.0, 64.0).roundToDouble();
      final foot = (c.maxHeight * 0.06).clamp(32.0, 72.0).roundToDouble();
      final pad = EdgeInsets.fromLTRB(side, top, side, foot);
      final w = c.maxWidth - pad.horizontal;
      final h = c.maxHeight - pad.vertical;
      // 30 lines per screen height at text size 1.0; larger text, fewer lines.
      final lineHeight = (MediaQuery.sizeOf(context).height / 30 * textScale.value).floorToDouble();
      final font = (lineHeight / 1.55).floorToDouble();
      final key = (w: w, h: h, font: font);
      if (_layoutKey != key) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _layoutKey != key) _paginate(w, h, font, lineHeight);
        });
      }
      if (_pages.isEmpty) return const Message('페이지 구성 중...');

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _turn(d.localPosition.dx < c.maxWidth / 2 ? -1 : 1),
        onLongPressStart: (d) {
          final delta = d.localPosition.dx < c.maxWidth / 2 ? -1 : 1;
          _hold?.cancel();
          _turn(delta);
          _hold = Timer.periodic(_holdRepeat, (_) => _turn(delta));
        },
        onLongPressEnd: (_) => _hold?.cancel(),
        onLongPressCancel: () => _hold?.cancel(),
        child: Stack(children: [
          Padding(
            padding: pad,
            child: Align(
              alignment: Alignment.topLeft,
              child: _pageBody(_pages[_page], lineHeight, font),
            ),
          ),
          if (_showIndicator)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: pad.bottom,
              child: Center(
                child: Text('${_page + 1} / ${_pages.length}',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(fontFamily: Eink.uiFont)),
              ),
            ),
        ]),
      );
    });
  }

  /// The exact style lines are drawn with, also given to the [Paginator].
  /// Text widgets merge in the Scaffold's DefaultTextStyle (bodyMedium, which
  /// has letter spacing), so measuring a bare style would overfill lines and
  /// clip their last character. This State's context is above the Scaffold,
  /// hence the theme lookup instead of DefaultTextStyle.of.
  TextStyle _bodyStyle(double font) => Theme.of(context).textTheme.bodyMedium!.merge(TextStyle(
        fontSize: font,
        fontFamily: Eink.readingFont,
        letterSpacing: 0,
        color: Theme.of(context).colorScheme.onSurface,
      ));

  Widget _pageBody(List<PageItem> items, double lineHeight, double font) {
    _disposeRecognizers();
    final cs = Theme.of(context).colorScheme;
    final visited = Store.instance.visited;
    final style = _bodyStyle(font);
    final strut = StrutStyle(fontSize: font, height: lineHeight / font, forceStrutHeight: true, fontFamily: Eink.readingFont);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final item in items)
        switch (item) {
          LineItem(:final runs, :final heading) => SizedBox(
              height: lineHeight,
              width: double.infinity,
              child: Text.rich(
                TextSpan(style: heading ? style.merge(_titleFace(font)) : style, children: [
                  for (final r in runs)
                    if (r.href == null)
                      TextSpan(text: r.text)
                    else
                      _linkSpan(r, visited),
                ]),
                strutStyle: strut,
                // The Paginator measures unscaled; pages are fixed by design.
                textScaler: TextScaler.noScaling,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
              ),
            ),
          ImageItem(:final url, :final lines) => SizedBox(
              height: lines * lineHeight,
              width: double.infinity,
              child: Image.network(
                // Chrome preview: through the local proxy, which adds the Referer.
                webProxied(url, referer: Sources.refererFor(widget.site)),
                fit: BoxFit.contain,
                headers: kWeb ? null : {'Referer': Sources.refererFor(widget.site), 'User-Agent': 'Mozilla/5.0'},
                // No frameBuilder: the image appears at once, without a fade.
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : const Center(child: Text('[이미지 불러오는 중]')),
                errorBuilder: (_, _, _) => Center(child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(border: Border.all(color: cs.onSurface)),
                  child: const Text('[이미지를 불러올 수 없음]'),
                )),
              ),
            ),
        },
    ]);
  }

  /// Links as in the legacy app: Dotum bold, underlined. Paginated with this
  /// face, so visited links (normal weight) are never wider than measured.
  static const _linkFace = TextStyle(fontFamily: Eink.uiFont, fontWeight: FontWeight.w700);

  /// Title on page 1: Batang, a step larger. It must stay below the line
  /// height (font * 1.55), since each title line takes one line slot.
  static TextStyle _titleFace(double font) => TextStyle(fontSize: (font * 1.3).floorToDouble(), height: 1);

  TextSpan _linkSpan(Run run, Set<String> visited) {
    final recognizer = TapGestureRecognizer()..onTap = () => _openLink(run.href!);
    _recognizers.add(recognizer);
    final seen = visited.contains(_linkKey(run.href!));
    return TextSpan(
      text: run.text,
      recognizer: recognizer,
      // Unvisited: bold, solid underline. Visited: regular weight, dotted
      // underline, so it still reads as a link but clearly as one already
      // opened. Both are no wider than [_linkFace], which pagination measured.
      style: seen
          ? const TextStyle(
              fontFamily: Eink.uiFont,
              fontWeight: FontWeight.w400,
              decoration: TextDecoration.underline,
              decorationStyle: TextDecorationStyle.dotted,
            )
          : _linkFace.copyWith(decoration: TextDecoration.underline),
    );
  }
}
