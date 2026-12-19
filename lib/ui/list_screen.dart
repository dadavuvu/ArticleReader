import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/sites.dart';
import '../core/store.dart';
import 'nav_bar.dart';
import 'reader_screen.dart';
import 'theme.dart';

/// Board or channel list. Site pages are fetched into a buffer; the screen
/// shows one fixed-size window of it, and the window offset is saved.
class ListScreen extends StatefulWidget {
  const ListScreen({super.key, required this.site, required this.id});
  final Site site;
  final String id;

  @override
  State<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<ListScreen> {
  /// Two lines of text and little else, so a screen holds more posts.
  static const _rowHeight = 56.0;

  /// Upper bound of site pages fetched in one go when restoring an offset.
  static const _maxPagesPerFill = 10;

  final _buffer = <ListRow>[];
  final _seen = <String>{};
  var _nextPage = 1;
  var _hasMore = true;
  var _offset = 0;
  var _pageSize = 0;
  var _name = '';
  var _loading = false;
  String? _error;
  var _restoreNote = false;
  var _disposed = false;
  var _generation = 0;

  Item get _item => Item(site: widget.site, id: widget.id, title: _name.isEmpty ? widget.id : _name, offset: _offset);

  @override
  void initState() {
    super.initState();
    final saved = Store.instance.recent.where((i) => i.isList && i.site == widget.site && i.id == widget.id);
    if (saved.isNotEmpty) {
      _offset = saved.first.offset;
      _name = saved.first.title;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _reset() {
    _generation++;
    _buffer.clear();
    _seen.clear();
    _nextPage = 1;
    _hasMore = true;
    _error = null;
    _loading = false;
    _fill();
    setState(() {});
  }

  /// Fetch site pages until the buffer holds [_offset] + one window, the site
  /// has no more rows, or the per-call cap is reached.
  Future<void> _fill() async {
    if (_loading || _pageSize == 0) return;
    final generation = _generation;
    final needed = _offset + _pageSize;
    if (_buffer.length >= needed || !_hasMore) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    var fetched = 0;
    try {
      while (_buffer.length < needed && _hasMore && fetched < _maxPagesPerFill) {
        final page = await Sources.list(widget.site, widget.id, _nextPage);
        if (_disposed || generation != _generation) return;
        fetched++;
        _nextPage++;
        if (page.name.isNotEmpty) _name = page.name;
        var added = 0;
        for (final row in page.rows) {
          if (_seen.add(row.articleNo)) {
            _buffer.add(row);
            added++;
          }
        }
        // A page with nothing new is the end (or a repeat after new posts shifted it).
        if (page.rows.isEmpty || added == 0) _hasMore = false;
      }
      if (_buffer.length < needed && _hasMore) {
        // Cap reached before the saved offset: show the end of what we have.
        _restoreNote = true;
        _offset = (_buffer.length - _pageSize).clamp(0, _buffer.length);
      }
      await Store.instance.addRecent(_item);
    } catch (e) {
      if (_disposed || generation != _generation) return;
      _error = e.toString();
    } finally {
      if (!_disposed && generation == _generation) setState(() => _loading = false);
    }
  }

  void _move(int delta) {
    final next = (_offset + delta).clamp(0, _buffer.length);
    if (next == _offset) return;
    setState(() => _offset = next);
    Store.instance.setListOffset(_item, _offset);
    _fill();
  }

  bool get _canNext => _offset + _pageSize < _buffer.length || _hasMore;

  @override
  Widget build(BuildContext context) {
    final store = Store.instance;
    final visited = store.visited;
    final bookmarked = store.bookmarks.contains(_item.key);
    return Scaffold(
      key: Eink.themeKey(context),
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          TopBar(title: _name.isEmpty ? widget.id : _name, actions: [
            PlainIconButton(Icons.star, '즐겨찾기', () async {
              await store.addRecent(_item);
              await store.toggleBookmark(_item.key);
              setState(() {});
            }, selected: bookmarked),
          ]),
          Expanded(child: LayoutBuilder(builder: (context, c) {
            final size = (c.maxHeight / _rowHeight).floor().clamp(1, 100);
            if (size != _pageSize) {
              _pageSize = size;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!_disposed) _fill();
              });
            }
            return _body(visited);
          })),
          Pager(
            label: '${_pageSize == 0 ? 1 : _offset ~/ _pageSize + 1}',
            onPrev: _offset > 0 ? () => _move(-_pageSize) : null,
            onNext: _canNext && !_loading ? () => _move(_pageSize) : null,
          ),
          NavBar(onRefresh: _reset),
        ]),
      ),
    );
  }

  Widget _body(Set<String> visited) {
    if (_error != null && _buffer.length <= _offset) return ErrorBox(_error!, onRetry: _fill);
    if (_buffer.isEmpty) {
      return _loading ? const Message('불러오는 중...') : const Message('글이 없습니다.', icon: Icons.inbox);
    }
    final end = (_offset + _pageSize).clamp(0, _buffer.length);
    final rows = _buffer.sublist(_offset.clamp(0, _buffer.length), end);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final row in rows) _rowTile(row, visited.contains(Store.visitKey(widget.site, widget.id, row.articleNo))),
      if (_loading) const Padding(padding: EdgeInsets.all(8), child: Center(child: Text('불러오는 중...'))),
      if (_restoreNote) const Padding(padding: EdgeInsets.all(8), child: Text('저장된 위치까지 불러오지 못해 끝부분을 표시합니다.')),
      // A later site page failed; the rows so far stay.
      if (_error != null && !_loading)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(child: Text(ErrorBox.describe(_error!))),
            ErrorBox.retryButton(_error!, _fill),
          ]),
        ),
    ]);
  }

  Widget _rowTile(ListRow row, bool visited) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () async {
        await pushPlain<void>(context, ReaderScreen(site: widget.site, id: widget.id, articleNo: row.articleNo));
        if (mounted) setState(() {});
      },
      child: Container(
        height: _rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        // Read posts sit on the grey band, so they stand out in a list.
        decoration: BoxDecoration(
          color: visited ? cs.surfaceContainerHighest : null,
          border: Border(bottom: Eink.hairline(context)),
        ),
        child: Row(children: [
          if (visited) ...[Icon(Icons.check_circle, size: 20, color: cs.onSurfaceVariant), const SizedBox(width: 12)],
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                TextSpan(children: [
                  // Legacy badge: outlined box in front of the title.
                  if (row.badge.isNotEmpty)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(border: Border.all(color: cs.onSurface)),
                        child: Text(row.badge, style: text.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  TextSpan(text: row.title),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                // As in the legacy list: unvisited bold and underlined, visited
                // light, here also in the grey and marked with a check.
                style: text.bodyLarge?.copyWith(
                  fontWeight: visited ? FontWeight.w300 : FontWeight.w700,
                  decoration: visited ? null : TextDecoration.underline,
                  color: visited ? cs.onSurfaceVariant : null,
                ),
              ),
              Text('${row.author}  ·  #${row.articleNo}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          ),
        ]),
      ),
    );
  }
}
