import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'fetcher.dart';
import 'models.dart';

/// Target of an in-app link.
class LinkTarget {
  final Site site;
  final String id;
  final String articleNo;
  const LinkTarget(this.site, this.id, this.articleNo);
}

/// DCInside and Arca Live scraping. Parsers are plain functions of the HTML
/// so they can be tested without network.
class Sources {
  Sources._();

  static const _dcHost = 'https://gall.dcinside.com';
  static const _arcaHost = 'https://arca.live';

  static final _redirect = RegExp(r'''location\.replace\(\s*["']([^"']+)["']''');

  /// Referer header the image CDNs expect.
  static String refererFor(Site site) => site == Site.dc ? '$_dcHost/' : '$_arcaHost/';

  // ---- list ----

  static Future<ListPage> list(Site site, String id, int page) {
    return switch (site) {
      Site.dc => _dcList(id, page),
      Site.arca => _arcaList(id, page),
      Site.text => throw ArgumentError('text has no list'),
    };
  }

  static Future<String> _fetchFollowingRedirect(String url) async {
    var body = await Fetcher.instance.html(url);
    final m = _redirect.firstMatch(body);
    if (m != null) body = await Fetcher.instance.html(Uri.parse(url).resolve(m.group(1)!).toString());
    return body;
  }

  /// Galleries that are not minor galleries. `/mgallery/` redirects them to
  /// `/board/` and drops `page`, so they must be asked on `/board/` directly.
  static final _regularGalleries = <String>{};

  static Future<ListPage> _dcList(String id, int page) async {
    // The legacy app's query.
    final q = 'id=${Uri.encodeQueryComponent(id)}&page=$page';
    if (!_regularGalleries.contains(id)) {
      final (body, finalUri) = await Fetcher.instance.fetch('$_dcHost/mgallery/board/lists/?$q');
      if (finalUri.path.startsWith('/mgallery/')) return parseDcList(body);
      _regularGalleries.add(id);
      if (page == 1) return parseDcList(body);
    }
    return parseDcList(await Fetcher.instance.html('$_dcHost/board/lists/?$q'));
  }

  /// Selectors and rules as in the legacy app (components/dc/list.js).
  static ListPage parseDcList(String body) {
    final doc = html_parser.parse(body);
    if (doc.querySelector('.delet') != null || (doc.head?.innerHtml.contains('해당 갤러리는 존재하지 않습니다') ?? false)) {
      throw const ScrapeException('GALLERY_NOT_FOUND');
    }
    // Only the first text node: the rest of the heading is buttons.
    final name = _nonEmpty(doc.querySelector('.page_head > * > * > *')?.nodes.firstOrNull?.text) ?? '';
    final rows = <ListRow>[];
    for (final tr in doc.querySelectorAll('.gall_list tbody tr.ub-content')) {
      if (tr.classes.contains('notice_cont') || !tr.classes.contains('us-post')) continue;
      if (tr.querySelector('.icon_notice') != null) continue;
      final no = _nonEmpty(tr.attributes['data-no']) ?? _nonEmpty(tr.querySelector('td.gall_num')?.text);
      if (no == null) continue;
      final a = tr.querySelector('td.gall_tit a.ub-word') ?? tr.querySelector('td.gall_tit > a:not(.reply_num)');
      if (a == null) continue;
      final nick = tr.querySelector('.nickname');
      final author = _nonEmpty(nick?.attributes['title']) ??
          _nonEmpty(nick?.text) ??
          _nonEmpty(tr.querySelector('.wr_name')?.text) ??
          '';
      rows.add(ListRow(no, a.text.trim(), author));
    }
    return ListPage(name, rows);
  }

  /// [s] trimmed, or null if that leaves nothing (JS `?.trim() ||`).
  static String? _nonEmpty(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  static Future<ListPage> _arcaList(String id, int page) async {
    final body = await Fetcher.instance.html('$_arcaHost/b/${Uri.encodeComponent(id)}?p=$page');
    return parseArcaList(body, id);
  }

  static final _arcaNo = RegExp(r'/b/[^/]+/(\d+)');

  /// Selectors and rules as in the legacy app (components/arcalive/list.js).
  static ListPage parseArcaList(String body, String channelId) {
    final doc = html_parser.parse(body);
    if (doc.querySelector('.error-code') != null) throw const ScrapeException('UNKNOWN_GALLERY');
    final name = _nonEmpty(doc.querySelector('.head > .title')?.text) ?? channelId;
    final rows = <ListRow>[];
    for (final a in doc.querySelectorAll('.article-list > .list-table a.vrow.column')) {
      if (a.classes.contains('notice')) continue;
      final badge = _nonEmpty(a.querySelector('.badge.badge-success')?.text) ?? '';
      final titleEl = a.querySelector('.title') ?? a.querySelector('.vcol.col-title');
      if (titleEl == null) continue;
      // The first child is the title text; badges and comment counts follow.
      final title = _nonEmpty(titleEl.nodes.firstOrNull?.text) ?? titleEl.text.trim();
      final author = _nonEmpty(a.querySelector('.user-info > span:nth-child(1)')?.text) ??
          _nonEmpty(a.querySelector('.user-info')?.text) ??
          '';
      final no = _arcaNo.firstMatch(a.attributes['href'] ?? '')?.group(1);
      if (no == null) continue;
      rows.add(ListRow(no, title, author, badge));
    }
    return ListPage(name, rows);
  }

  // ---- article ----

  static Future<Article> article(Site site, String id, String no) {
    return switch (site) {
      Site.dc => _dcArticle(id, no),
      Site.arca => _arcaArticle(id, no),
      Site.text => throw ArgumentError('text is local'),
    };
  }

  static Future<Article> _dcArticle(String id, String no) async {
    final body = await _fetchFollowingRedirect(
        '$_dcHost/mgallery/board/view/?id=${Uri.encodeQueryComponent(id)}&no=${Uri.encodeQueryComponent(no)}');
    return parseDcArticle(body);
  }

  static Article parseDcArticle(String body) {
    final doc = html_parser.parse(body);
    final content = doc.querySelector('.writing_view_box');
    if (content == null) {
      throw ScrapeException(doc.querySelector('.gall_list') == null && doc.querySelector('.view_content_wrap') == null
          ? 'ARTICLE_NOT_FOUND'
          : 'CONTENT_NOT_FOUND');
    }
    final title = doc.querySelector('.title_subject')?.text.trim() ?? '';
    final writer = doc.querySelector('.gall_writer');
    // The body proper is .write_div. The rest of .writing_view_box is the
    // video tip, ad slots and the gallery notice. Link previews (.og-div) and
    // the spoiler banner are dropped, as in the legacy app.
    final main = content.querySelector('.write_div') ?? content;
    for (final e in main.querySelectorAll('.og-div, #spoiler_warning')) {
      e.remove();
    }
    final author = (writer?.attributes['data-nick'] ?? writer?.querySelector('.nickname')?.text ?? '').trim();
    final blocks = toBlocks(main, _dcHost, imageAttrs: const ['data-original', 'src']);
    return Article(title, author, _firstImage(blocks), blocks);
  }

  static Future<Article> _arcaArticle(String id, String no) async {
    final body = await Fetcher.instance.html('$_arcaHost/b/${Uri.encodeComponent(id)}/${Uri.encodeComponent(no)}');
    return parseArcaArticle(body);
  }

  static Article parseArcaArticle(String body) {
    final doc = html_parser.parse(body);
    if (doc.querySelector('.error-code') != null) throw const ScrapeException('ARTICLE_NOT_FOUND');
    final content = doc.querySelector('.article-content');
    if (content == null) throw const ScrapeException('CONTENT_NOT_FOUND');
    // As in the legacy app (components/arcalive/article.js): the category
    // badge is not part of the title.
    final titleEl = doc.querySelector('.article-head .title-row .title');
    titleEl?.querySelector('.badge')?.remove();
    final title = titleEl?.text.trim() ?? '';
    final author = doc.querySelector('.member-info .user-info a')?.text.trim() ?? '';
    final blocks = toBlocks(content, _arcaHost, imageAttrs: const ['data-src', 'src']);
    return Article(title, author, _firstImage(blocks), blocks);
  }

  static String _firstImage(List<Block> blocks) {
    for (final b in blocks) {
      if (b is ImageBlock) return b.url;
    }
    return '';
  }

  // ---- links ----

  /// Maps a DC or Arca article URL to an in-app target, or null for any other link.
  static LinkTarget? parseLink(String href) {
    final uri = Uri.tryParse(href);
    if (uri == null) return null;
    final host = uri.host;
    if (host == 'arca.live') {
      final m = RegExp(r'^/b/([^/]+)/(\d+)').firstMatch(uri.path);
      if (m != null) return LinkTarget(Site.arca, m.group(1)!, m.group(2)!);
    } else if (host == 'gall.dcinside.com' || host == 'm.dcinside.com') {
      final id = uri.queryParameters['id'], no = uri.queryParameters['no'];
      if (id != null && no != null && int.tryParse(no) != null) return LinkTarget(Site.dc, id, no);
      final m = RegExp(r'^/board/([^/]+)/(\d+)$').firstMatch(uri.path);
      if (m != null) return LinkTarget(Site.dc, m.group(1)!, m.group(2)!);
    }
    return null;
  }

  // ---- HTML to blocks ----

  static const _skipTags = {'script', 'style', 'iframe', 'form', 'noscript', 'button', 'input', 'svg', 'video', 'audio'};
  static const _blockTags = {
    'p', 'div', 'li', 'ul', 'ol', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'tr', 'table', 'blockquote', 'pre', 'hr', 'section', 'figure'
  };

  /// Converts scraped HTML to plain text runs and images. Anything not
  /// listed here (scripts, handlers, styles, iframes) is dropped by design.
  static List<Block> toBlocks(Element root, String baseUrl, {required List<String> imageAttrs}) {
    final out = <Block>[];
    var runs = <Run>[];
    final base = Uri.parse(baseUrl);

    void flush() {
      if (runs.isEmpty) return;
      final hadBreak = runs.any((r) => r.text.contains('\n'));
      // Trim edge whitespace, collapse 3+ newlines to a single blank line.
      final merged = <Run>[];
      for (final r in runs) {
        final t = r.text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
        if (t.isNotEmpty) merged.add(Run(t, r.href));
      }
      runs = [];
      while (merged.isNotEmpty && merged.first.text.trim().isEmpty) {
        merged.removeAt(0);
      }
      while (merged.isNotEmpty && merged.last.text.trim().isEmpty) {
        merged.removeLast();
      }
      if (merged.isEmpty) {
        // A paragraph that is only line breaks is an intentional blank line.
        final last = out.isEmpty ? null : out.last;
        final lastIsBlank = last is ParaBlock && last.runs.length == 1 && last.runs.first.text.isEmpty;
        if (hadBreak && last != null && !lastIsBlank) out.add(const ParaBlock([Run('')]));
        return;
      }
      merged[0] = Run(merged.first.text.trimLeft(), merged.first.href);
      merged[merged.length - 1] = Run(merged.last.text.trimRight(), merged.last.href);
      out.add(ParaBlock(merged));
    }

    String? imageUrl(Element img) {
      for (final attr in imageAttrs) {
        final v = img.attributes[attr];
        if (v != null && v.isNotEmpty && !v.startsWith('data:')) return base.resolve(v).toString();
      }
      return null;
    }

    void walk(Node node, String? href) {
      if (node is Text) {
        final t = node.text.replaceAll(RegExp(r'\s+'), ' ');
        if (t.isNotEmpty) runs.add(Run(t, href));
        return;
      }
      if (node is! Element) return;
      final tag = node.localName ?? '';
      if (_skipTags.contains(tag)) return;
      if (tag == 'br') {
        runs.add(Run('\n', href));
        return;
      }
      if (tag == 'img') {
        final url = imageUrl(node);
        if (url != null) {
          flush();
          out.add(ImageBlock(url));
        }
        return;
      }
      final isBlock = _blockTags.contains(tag);
      if (isBlock) flush();
      var childHref = href;
      if (tag == 'a') {
        final h = node.attributes['href'];
        if (h != null && h.isNotEmpty && !h.toLowerCase().startsWith('javascript:')) {
          childHref = base.resolve(h).toString();
        }
      }
      for (final c in node.nodes) {
        walk(c, childHref);
      }
      if (isBlock) flush();
    }

    walk(root, null);
    flush();
    return out;
  }
}
