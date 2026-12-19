import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/net.dart';
import '../core/sites.dart';
import '../core/store.dart';
import '../core/text_decode.dart';
import 'list_screen.dart';
import 'nav_bar.dart';
import 'reader_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _columns = 3;
  static const _rows = 3;
  static const _perPage = _columns * _rows;

  final _idCtrl = TextEditingController();
  final _noCtrl = TextEditingController();
  var _goSite = Site.dc;
  var _page = 0;
  var _selecting = false;
  final _selected = <String>{};
  String? _status;

  @override
  void dispose() {
    _idCtrl.dispose();
    _noCtrl.dispose();
    super.dispose();
  }

  /// Bookmarked items first, otherwise most recent first.
  List<Item> _items(Set<String> bookmarks) {
    final all = Store.instance.recent;
    return [...all.where((i) => bookmarks.contains(i.key)), ...all.where((i) => !bookmarks.contains(i.key))];
  }

  Future<void> _open(Item item) async {
    final Widget screen = item.isList
        ? ListScreen(site: item.site, id: item.id)
        : ReaderScreen(site: item.site, id: item.id, articleNo: item.articleNo);
    await pushPlain<void>(context, screen);
    if (mounted) setState(() {});
  }

  Future<void> _go() async {
    final id = _idCtrl.text.trim(), no = _noCtrl.text.trim();
    if (id.isEmpty || id.contains('/')) {
      setState(() => _status = '갤러리/채널 ID를 입력하세요.');
      return;
    }
    if (no.isNotEmpty && int.tryParse(no) == null) {
      setState(() => _status = '글 번호는 숫자여야 합니다.');
      return;
    }
    setState(() => _status = null);
    final Widget screen = no.isEmpty
        ? ListScreen(site: _goSite, id: id)
        : ReaderScreen(site: _goSite, id: id, articleNo: no);
    await pushPlain<void>(context, screen);
    if (mounted) setState(() {});
  }

  Future<void> _openSettings() async {
    await pushPlain<void>(context, SettingsScreen(onDataChanged: () {
      _selected.clear();
      _selecting = false;
      _page = 0;
    }));
    // Theme or restored data may have changed.
    if (mounted) setState(() {});
  }

  Future<void> _importText() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['txt']);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final text = await decodeText(bytes);
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      final item = Item(site: Site.text, id: id, title: file.name.replaceFirst(RegExp(r'\.txt$', caseSensitive: false), ''));
      final store = Store.instance;
      await store.writeText(id, text);
      await store.addRecent(item);
      await store.addBookmark(item.key); // keep imported files out of "clear all"
      setState(() => _status = '"${item.title}"을(를) 가져왔습니다.');
    } catch (e) {
      setState(() => _status = '가져오기 실패: $e');
    }
  }

  Future<void> _deleteKeys(Set<String> keys) async {
    await Store.instance.removeRecent(keys);
    setState(() {
      _selected.removeAll(keys);
      if (_selected.isEmpty) _selecting = false;
    });
  }

  /// Custom name for a bookmarked item. 원래 이름 clears it.
  Future<void> _rename(Item item) async {
    final ctrl = TextEditingController(text: Store.instance.displayName(item));
    final name = await showPlain<String>(context, (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const DialogTitle('이름 바꾸기'),
      TextField(
        controller: ctrl,
        autofocus: true,
        decoration: InputDecoration(hintText: item.title.isEmpty ? item.id : item.title),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      DialogActions([
        PlainButton('원래 이름', () => Navigator.pop(ctx, '')),
        PlainButton('취소', () => Navigator.pop(ctx)),
        PlainButton('저장', () => Navigator.pop(ctx, ctrl.text), filled: true, icon: Icons.check),
      ]),
    ]));
    ctrl.dispose();
    if (name == null) return;
    await Store.instance.setCustomName(item.key, name);
    if (mounted) setState(() {});
  }

  Future<void> _clearAll() async {
    final ok = await showPlain<bool>(context, (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const DialogTitle('전체 삭제'),
      Text('즐겨찾기하지 않은 항목을 모두 삭제할까요?', style: Theme.of(ctx).textTheme.bodyMedium),
      DialogActions([
        PlainButton('취소', () => Navigator.pop(ctx, false)),
        PlainButton('삭제', () => Navigator.pop(ctx, true), filled: true, icon: Icons.delete),
      ]),
    ]));
    if (ok != true) return;
    final bookmarks = Store.instance.bookmarks;
    await _deleteKeys({for (final i in Store.instance.recent) if (!bookmarks.contains(i.key)) i.key});
    setState(() => _page = 0);
  }

  @override
  Widget build(BuildContext context) {
    final store = Store.instance;
    final bookmarks = store.bookmarks;
    final items = _items(bookmarks);
    final pages = (items.length / _perPage).ceil().clamp(1, 1 << 20);
    if (_page >= pages) _page = pages - 1;
    final shown = items.skip(_page * _perPage).take(_perPage).toList();

    return Scaffold(
      key: Eink.themeKey(context),
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          TopBar(title: 'ArticleReader', actions: [
            PlainIconButton(Icons.note_add, 'TXT 가져오기', _importText),
            PlainIconButton(Icons.checklist, _selecting ? '선택 끝' : '선택', () => setState(() {
              _selecting = !_selecting;
              _selected.clear();
            }), selected: _selecting),
            PlainIconButton(Icons.delete_sweep, '전체 삭제', _clearAll),
            PlainIconButton(Icons.settings, '설정', _openSettings),
          ]),
          _goBar(),
          if (_selecting) _selectionBar(),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(alignment: Alignment.centerLeft, child: Text(_status!, style: Theme.of(context).textTheme.bodyMedium)),
            ),
          Expanded(child: _grid(shown, bookmarks)),
          Pager(
            label: '${_page + 1} / $pages',
            onPrev: _page > 0 ? () => setState(() => _page--) : null,
            onNext: _page < pages - 1 ? () => setState(() => _page++) : null,
          ),
          NavBar(onRefresh: () => setState(() {})),
        ]),
      ),
    );
  }

  Widget _goBar() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(children: [
          Segmented<Site>(
            options: const {Site.dc: 'DC', Site.arca: '아카'},
            value: _goSite,
            onChanged: (s) => setState(() => _goSite = s),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: TextField(
              controller: _idCtrl,
              decoration: InputDecoration(hintText: _goSite == Site.dc ? '갤러리 ID' : '채널 ID'),
              textInputAction: TextInputAction.next,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(
              controller: _noCtrl,
              decoration: const InputDecoration(hintText: '글 번호'),
              keyboardType: TextInputType.number,
              onSubmitted: (_) => _go(),
            ),
          ),
          const SizedBox(width: 8),
          PlainButton('이동', _go, filled: true, compact: true),
        ]),
      );

  Widget _selectionBar() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Row(children: [
          Expanded(child: Text('${_selected.length}개 선택됨', style: Theme.of(context).textTheme.titleSmall)),
          PlainButton('삭제', _selected.isEmpty ? null : () => _deleteKeys({..._selected}), compact: true, icon: Icons.delete),
          const SizedBox(width: 8),
          PlainButton('완료', () => setState(() {
            _selecting = false;
            _selected.clear();
          }), compact: true),
        ]),
      );

  Widget _grid(List<Item> shown, Set<String> bookmarks) {
    if (shown.isEmpty) return const Message('최근 본 글이 없습니다.', icon: Icons.auto_stories);
    return LayoutBuilder(builder: (context, c) {
      const gap = 12.0;
      final cellW = (c.maxWidth - gap * (_columns + 1)) / _columns;
      final cellH = (c.maxHeight - gap * (_rows + 1)) / _rows;
      return Padding(
        padding: const EdgeInsets.all(gap),
        child: Column(children: [
          for (var r = 0; r < _rows; r++) ...[
            if (r > 0) const SizedBox(height: gap),
            SizedBox(
              height: cellH,
              child: Row(children: [
                for (var col = 0; col < _columns; col++) ...[
                  if (col > 0) const SizedBox(width: gap),
                  SizedBox(
                    width: cellW,
                    child: r * _columns + col < shown.length ? _card(shown[r * _columns + col], bookmarks) : null,
                  ),
                ],
              ]),
            ),
          ],
        ]),
      );
    });
  }

  Widget _card(Item item, Set<String> bookmarks) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final marked = bookmarks.contains(item.key);
    final picked = _selected.contains(item.key);
    final badge = switch (item.site) { Site.dc => 'DC', Site.arca => 'Arca', Site.text => 'TXT' };

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_selecting) {
          setState(() => picked ? _selected.remove(item.key) : _selected.add(item.key));
        } else {
          _open(item);
        }
      },
      child: PlainCard(
        selected: picked,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              _cover(item),
              Positioned(
                left: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  // Legacy site badge: small outlined box on the surface colour.
                  decoration: BoxDecoration(color: cs.surface, border: Border.all(color: cs.onSurface), borderRadius: BorderRadius.circular(3)),
                  child: Text(item.isList ? '$badge 목록' : badge, style: text.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                child: _selecting
                    ? PlainIconButton(picked ? Icons.check : Icons.circle_outlined, '선택', null,
                        selected: picked, background: true, compact: true)
                    : Row(children: [
                        if (!marked) PlainIconButton(Icons.close, '삭제', () => _deleteKeys({item.key}), background: true, compact: true),
                        if (marked) PlainIconButton(Icons.edit, '이름 바꾸기', () => _rename(item), background: true, compact: true),
                        // Filled star either way; bookmarked inverts the disc.
                        PlainIconButton(Icons.star, '즐겨찾기', () async {
                          await Store.instance.toggleBookmark(item.key);
                          setState(() {});
                        }, selected: marked, background: true, compact: true),
                      ]),
              ),
            ]),
          ),
          Container(
            height: 62,
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            decoration: BoxDecoration(border: Border(top: Eink.hairline(context))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(Store.instance.displayName(item),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: text.labelLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.2)),
              ),
              if (item.author.isNotEmpty)
                Text(item.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _cover(Item item) {
    // The placeholder is black on white; invert it in dark mode so it does not
    // flash a white block on an otherwise black screen.
    final Widget placeholder = Theme.of(context).brightness == Brightness.dark
        ? const ColorFiltered(
            colorFilter: ColorFilter.matrix([-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0]),
            child: Image(image: AssetImage('assets/placeholder.png'), fit: BoxFit.cover),
          )
        : const Image(image: AssetImage('assets/placeholder.png'), fit: BoxFit.cover);
    if (item.thumbnail.isEmpty) return placeholder;
    return Image.network(
      // Chrome preview: through the local proxy, which adds the Referer.
      webProxied(item.thumbnail, referer: Sources.refererFor(item.site)),
      fit: BoxFit.cover,
      headers: kWeb ? null : {'Referer': Sources.refererFor(item.site), 'User-Agent': 'Mozilla/5.0'},
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}
