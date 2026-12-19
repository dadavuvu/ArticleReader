/// Content sources. `text` is a locally imported TXT file.
enum Site { dc, arca, text }

/// One row in a board/channel list.
class ListRow {
  final String articleNo;
  final String title;
  final String author;
  final String badge;
  const ListRow(this.articleNo, this.title, this.author, [this.badge = '']);
}

/// One fetched list page.
class ListPage {
  final String name;
  final List<ListRow> rows;
  const ListPage(this.name, this.rows);
}

/// Inline text piece. [href] is an absolute URL or null.
class Run {
  final String text;
  final String? href;
  const Run(this.text, [this.href]);
}

sealed class Block {
  const Block();
}

class ParaBlock extends Block {
  final List<Run> runs;
  const ParaBlock(this.runs);
}

class ImageBlock extends Block {
  final String url;
  const ImageBlock(this.url);
}

/// Parsed article.
class Article {
  final String title;
  final String author;
  final String thumbnail;
  final List<Block> blocks;
  const Article(this.title, this.author, this.thumbnail, this.blocks);
}

/// Error with a stable code that the UI can show.
class ScrapeException implements Exception {
  final String code;

  /// Underlying error text, for debugging only. Not shown as the message.
  final String? cause;
  const ScrapeException(this.code, [this.cause]);
  @override
  String toString() => cause == null ? code : '$code ($cause)';
}

/// Entry in the recent list. Field names in [toJson] match the legacy
/// localStorage format so backups stay interchangeable.
class Item {
  final Site site;
  final String id;
  final String? articleNo;
  final String title;
  final String author;
  final String thumbnail;
  final int offset;

  const Item({
    required this.site,
    required this.id,
    this.articleNo,
    this.title = '',
    this.author = '',
    this.thumbnail = '',
    this.offset = 0,
  });

  bool get isList => site != Site.text && articleNo == null;

  /// Same key format as the legacy bookmarks.
  String get key => switch (site) {
        Site.text => 'text_$id',
        _ => isList ? '${id}_list' : '${id}_$articleNo',
      };

  Item copyWith({int? offset, String? title}) => Item(
        site: site,
        id: id,
        articleNo: articleNo,
        title: title ?? this.title,
        author: author,
        thumbnail: thumbnail,
        offset: offset ?? this.offset,
      );

  static Item? fromJson(Map<String, dynamic> j) {
    String s(String k) => (j[k] ?? '').toString();
    final title = s('title'), author = s('author'), thumb = s('thumbnail');
    final offset = j['offset'] is num ? (j['offset'] as num).toInt() : 0;
    if (j['textId'] != null) {
      return Item(site: Site.text, id: s('textId'), title: title, author: author, thumbnail: thumb);
    }
    final isList = j['isListItem'] == true;
    final no = isList ? null : s('articleNo');
    if (!isList && (no == null || no.isEmpty)) return null;
    if (j['channelId'] != null) {
      return Item(site: Site.arca, id: s('channelId'), articleNo: no, title: title, author: author, thumbnail: thumb, offset: offset);
    }
    if (j['boardId'] != null) {
      return Item(site: Site.dc, id: s('boardId'), articleNo: no, title: title, author: author, thumbnail: thumb, offset: offset);
    }
    return null;
  }

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{};
    switch (site) {
      case Site.dc:
        m['boardId'] = id;
      case Site.arca:
        m['channelId'] = id;
      case Site.text:
        m['textId'] = id;
    }
    if (articleNo != null) m['articleNo'] = articleNo;
    if (isList) {
      m['isListItem'] = true;
      m['offset'] = offset;
    }
    m['title'] = title;
    m['author'] = author;
    m['thumbnail'] = thumbnail;
    m['source'] = switch (site) {
      Site.dc => isList ? '/dc/list' : '/dc/article',
      Site.arca => isList ? '/arcalive/list' : '/arcalive/article',
      Site.text => '/text/article',
    };
    return m;
  }
}
