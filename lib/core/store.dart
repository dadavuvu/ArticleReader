import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// All persistent state. Keys equal the legacy localStorage keys so backup
/// files from the old app restore unchanged.
class Store {
  Store._(this._prefs, this._textDir);

  static const kRecent = 'ArticleReaderRecentBooks';
  static const kBookmarks = 'ArticleReaderBookmarks';
  static const kVisited = 'ArticleReaderVisitedLinks';
  static const kPageRestore = 'ArticleReaderBookPageRestore';
  static const kTheme = 'theme';
  static const kChannel = 'ArticleReaderUpdateChannel';
  // New in this app (the legacy app had neither); backups without them
  // restore to the defaults.
  static const kTextScale = 'ArticleReaderTextScale';
  static const kUiScale = 'ArticleReaderUiScale';
  static const kLineSpacing = 'ArticleReaderLineSpacing';
  static const kMargin = 'ArticleReaderMargin';
  static const kMarginV = 'ArticleReaderMarginV';
  static const kLetterSpacing = 'ArticleReaderLetterSpacing';
  static const kReadingFont = 'ArticleReaderReadingFont';
  static const kReadingWeight = 'ArticleReaderReadingWeight';
  static const kHomeView = 'ArticleReaderHomeView';
  static const kCustomNames = 'ArticleReaderCustomNames';
  static const appKeys = [
    kRecent, kBookmarks, kVisited, kPageRestore, kTheme, kChannel, //
    kTextScale, kUiScale, kLineSpacing, kMargin, kReadingFont, kCustomNames, //
    kMarginV, kLetterSpacing, kReadingWeight, kHomeView,
  ];

  static const _maxPageRestore = 100;

  final SharedPreferences _prefs;

  /// Null in the Chrome preview: the web has no file system, so imported texts
  /// live in [_webTexts] for the session only. Android always has a directory.
  final Directory? _textDir;
  final _webTexts = <String, String>{};

  // Not final so tests can rebuild the store with fresh mock preferences.
  static late Store instance;

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    if (kIsWeb) {
      instance = Store._(prefs, null);
      return;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/texts');
    await dir.create(recursive: true);
    instance = Store._(prefs, dir);
  }

  Future<void> _write(String key, String value) async {
    if (!await _prefs.setString(key, value)) throw StateError('Could not save $key');
  }

  List<dynamic> _readList(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final v = jsonDecode(raw);
      return v is List ? v : [];
    } catch (_) {
      return [];
    }
  }

  // ---- recent ----

  List<Item> get recent => [
        for (final e in _readList(kRecent))
          if (e is Map<String, dynamic>) ?Item.fromJson(e),
      ];

  Future<void> _saveRecent(List<Item> items) =>
      _write(kRecent, jsonEncode([for (final i in items) i.toJson()]));

  /// Put [item] first and drop any older entry with the same key.
  Future<void> addRecent(Item item) async {
    final items = recent..removeWhere((i) => i.key == item.key);
    items.insert(0, item);
    await _saveRecent(items);
  }

  Future<void> setListOffset(Item list, int offset) async {
    final items = recent;
    final i = items.indexWhere((e) => e.key == list.key);
    if (i < 0) return;
    items[i] = items[i].copyWith(offset: offset);
    await _saveRecent(items);
  }

  Future<void> removeRecent(Set<String> keys) async {
    final items = recent;
    for (final i in items.where((i) => keys.contains(i.key) && i.site == Site.text)) {
      await _deleteText(i.id);
    }
    items.removeWhere((i) => keys.contains(i.key));
    await _saveRecent(items);
    final names = customNames;
    if (keys.any(names.containsKey)) {
      names.removeWhere((k, _) => keys.contains(k));
      await _write(kCustomNames, jsonEncode(names));
    }
  }

  // ---- custom names ----

  /// Names the user gave bookmarked items, by [Item.key]. Kept apart from the
  /// recent list, whose titles are rewritten from the site on every visit.
  Map<String, String> get customNames {
    try {
      final v = jsonDecode(_prefs.getString(kCustomNames) ?? '{}');
      if (v is Map) return {for (final e in v.entries) if (e.value is String) '${e.key}': e.value as String};
    } catch (_) {}
    return {};
  }

  /// The name shown for [item]: the custom one if set, else its title.
  String displayName(Item item) => customNames[item.key] ?? (item.title.isEmpty ? item.id : item.title);

  /// Sets or, for an empty [name], clears the custom name of [key].
  Future<void> setCustomName(String key, String name) async {
    final names = customNames;
    name.trim().isEmpty ? names.remove(key) : names[key] = name.trim();
    await _write(kCustomNames, jsonEncode(names));
  }

  // ---- bookmarks ----

  Set<String> get bookmarks => {for (final e in _readList(kBookmarks)) e.toString()};

  Future<void> toggleBookmark(String key) async {
    final b = bookmarks;
    if (!b.remove(key)) b.add(key);
    await _write(kBookmarks, jsonEncode(b.toList()));
  }

  Future<void> addBookmark(String key) async {
    final b = bookmarks..add(key);
    await _write(kBookmarks, jsonEncode(b.toList()));
  }

  // ---- visited links ----

  Set<String> get visited => {for (final e in _readList(kVisited)) e.toString()};

  /// Same URL format the legacy app stored, so imported history still matches.
  static String visitKey(Site site, String id, String no) => site == Site.arca
      ? '/arcalive?channelId=$id&articleNo=$no'
      : '/dc?boardId=$id&articleNo=$no';

  Future<void> markVisited(Site site, String id, String no) => markVisitedKey(visitKey(site, id, no));

  /// Any key in the visited set. External links use their raw URL, as the
  /// legacy app did.
  Future<void> markVisitedKey(String key) async {
    final v = visited;
    if (v.add(key)) await _write(kVisited, jsonEncode(v.toList()));
  }

  // ---- reading position ----

  bool _matches(dynamic e, Site site, String id, String no) {
    if (e is! Map) return false;
    // Legacy entries have no `site`; they were all written as DC.
    final s = e['site'] ?? 'dc';
    return s == site.name && '${e['boardId']}' == id && '${e['articleNo']}' == no;
  }

  int pageOf(Site site, String id, String no) {
    for (final e in _readList(kPageRestore)) {
      if (_matches(e, site, id, no)) {
        final p = (e as Map)['pageNo'];
        return p is num ? p.toInt() : 0;
      }
    }
    return 0;
  }

  Future<void> savePage(Site site, String id, String no, int page) async {
    final list = _readList(kPageRestore);
    list.removeWhere((e) => _matches(e, site, id, no));
    list.add({'type': 'dcinside', 'site': site.name, 'boardId': id, 'articleNo': no, 'pageNo': page});
    final trimmed = list.length > _maxPageRestore ? list.sublist(list.length - _maxPageRestore) : list;
    await _write(kPageRestore, jsonEncode(trimmed));
  }

  // ---- settings ----

  bool get dark => _prefs.getString(kTheme) == 'black';
  Future<void> setDark(bool v) => _write(kTheme, v ? 'black' : 'white');

  /// Value of a numeric setting, clamped and snapped (a backup may hold
  /// anything).
  double number(NumSetting s) {
    var raw = _prefs.getString(s.key);
    // One 여백 setting used to cover all four sides.
    if (raw == null && s == NumSetting.marginV) raw = _prefs.getString(kMargin);
    return s.snap(double.tryParse(raw ?? '') ?? s.fallback);
  }

  Future<void> setNumber(NumSetting s, double v) async {
    // From here on the two margins differ, so stop inheriting (see [number]).
    if (s == NumSetting.margin && !_prefs.containsKey(kMarginV)) {
      await _write(kMarginV, number(NumSetting.marginV).toString());
    }
    await _write(s.key, s.snap(v).toString());
  }

  /// Reader body in Dotum instead of Batang.
  bool get sansReading => _prefs.getString(kReadingFont) == 'dotum';
  Future<void> setSansReading(bool v) => _write(kReadingFont, v ? 'dotum' : 'batang');

  /// Reader body in bold.
  bool get boldReading => _prefs.getString(kReadingWeight) == 'bold';
  Future<void> setBoldReading(bool v) => _write(kReadingWeight, v ? 'bold' : 'normal');

  /// Puts every 본문 스타일 setting back to its default.
  Future<void> resetReading() async {
    for (final k in [kTextScale, kLineSpacing, kLetterSpacing, kMargin, kMarginV, kReadingFont, kReadingWeight]) {
      await _prefs.remove(k);
    }
  }

  /// Home screen as rows instead of cover cards.
  bool get homeList => _prefs.getString(kHomeView) == 'list';
  Future<void> setHomeList(bool v) => _write(kHomeView, v ? 'list' : 'grid');

  bool get testChannel => _prefs.getString(kChannel) == 'test';
  Future<void> setTestChannel(bool v) => _write(kChannel, v ? 'test' : 'stable');

  // ---- imported text files live outside prefs ----

  File _textFile(Directory dir, String id) => File('${dir.path}/$id.txt');

  Future<String> readText(String id) async {
    final dir = _textDir;
    if (dir == null) return _webTexts[id] ?? (throw const ScrapeException('TEXT_NOT_FOUND'));
    final f = _textFile(dir, id);
    if (!await f.exists()) throw const ScrapeException('TEXT_NOT_FOUND');
    return f.readAsString();
  }

  Future<void> writeText(String id, String content) async {
    final dir = _textDir;
    if (dir == null) {
      _webTexts[id] = content;
      return;
    }
    await _textFile(dir, id).writeAsString(content, flush: true);
  }

  Future<void> _deleteText(String id) async {
    final dir = _textDir;
    if (dir == null) {
      _webTexts.remove(id);
      return;
    }
    final f = _textFile(dir, id);
    if (await f.exists()) await f.delete();
  }

  /// Raw app keys for backup.
  Map<String, String> exportRaw() => {
        for (final k in appKeys)
          if (_prefs.getString(k) != null) k: _prefs.getString(k)!,
      };

  Future<void> replaceAllRaw(Map<String, String> data) async {
    for (final k in appKeys) {
      await _prefs.remove(k);
    }
    for (final e in data.entries) {
      await _write(e.key, e.value);
    }
  }

  Future<void> clearTexts() async {
    final dir = _textDir;
    if (dir == null) {
      _webTexts.clear();
      return;
    }
    await for (final f in dir.list()) {
      if (f is File) await f.delete();
    }
  }
}

/// A numeric setting with its range. Stored as a decimal string.
class NumSetting {
  const NumSetting._(this.key, {required this.min, required this.max, required this.step, this.fallback = 1.0});
  final String key;
  final double min, max, step, fallback;

  /// Reader text size. 1.0 = 30 lines of the default spacing per screen height.
  static const textScale = NumSetting._(Store.kTextScale, min: 0.5, max: 2.5, step: 0.05);

  /// Whole-interface zoom, 1.0 = as designed.
  static const uiScale = NumSetting._(Store.kUiScale, min: 0.8, max: 1.5, step: 0.05);

  /// Reader line height as a multiple of the font size.
  static const lineSpacing = NumSetting._(Store.kLineSpacing, min: 1.2, max: 3.0, step: 0.1, fallback: 1.6);

  /// Reader side margins, 1.0 = the default book margins.
  static const margin = NumSetting._(Store.kMargin, min: 0.5, max: 2.0, step: 0.05);

  /// Reader top and bottom margins, likewise.
  static const marginV = NumSetting._(Store.kMarginV, min: 0.5, max: 2.0, step: 0.05);

  /// Extra space between reader letters as a fraction of the font size.
  static const letterSpacing = NumSetting._(Store.kLetterSpacing, min: -0.05, max: 0.2, step: 0.01, fallback: 0);

  /// [v] clamped to the range and rounded to a step. Rounded to 2 decimals so
  /// steps compare equal (0.1 * 3 is not 0.3).
  double snap(double v) {
    final stepped = min + ((v.clamp(min, max) - min) / step).round() * step;
    return double.parse(stepped.clamp(min, max).toStringAsFixed(2));
  }
}
