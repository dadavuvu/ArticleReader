import 'dart:convert';

import 'models.dart';
import 'store.dart';

/// Backup file format, version 1, shared with the legacy web app:
/// `{app, version, exportedAt, data: {<storage key>: <string>}}`.
/// TXT contents are inlined into the recent list, as the legacy app stored them.
class Backup {
  Backup._();

  static const _app = 'ArticleReader';
  static const _version = 1;

  static Future<String> create() async {
    final store = Store.instance;
    final data = store.exportRaw();
    final items = <Map<String, dynamic>>[];
    for (final item in store.recent) {
      final json = item.toJson();
      if (item.site == Site.text) {
        try {
          json['content'] = await store.readText(item.id);
        } on ScrapeException {
          // File is gone; keep the entry without content.
        }
      }
      items.add(json);
    }
    data[Store.kRecent] = jsonEncode(items);
    return const JsonEncoder.withIndent('  ').convert({
      'app': _app,
      'version': _version,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'data': data,
    });
  }

  /// Validates first, then replaces all app data. Throws [FormatException]
  /// before any data is touched when the file is not a valid backup.
  static Future<void> restore(String source) async {
    final Object? decoded = jsonDecode(source);
    if (decoded is! Map || decoded['app'] != _app || decoded['version'] != _version) {
      throw const FormatException('NOT_A_BACKUP');
    }
    final data = decoded['data'];
    if (data is! Map) throw const FormatException('NOT_A_BACKUP');

    final raw = <String, String>{};
    for (final key in Store.appKeys) {
      final v = data[key];
      if (v == null) continue;
      raw[key] = v is String ? v : jsonEncode(v);
    }

    final texts = <String, String>{};
    final recentRaw = raw[Store.kRecent];
    if (recentRaw != null) {
      final list = jsonDecode(recentRaw);
      if (list is! List) throw const FormatException('NOT_A_BACKUP');
      for (final e in list) {
        if (e is Map<String, dynamic> && e['textId'] != null) {
          final content = e.remove('content');
          if (content is String) texts['${e['textId']}'] = content;
        }
      }
      raw[Store.kRecent] = jsonEncode(list);
    }

    final store = Store.instance;
    await store.clearTexts();
    for (final e in texts.entries) {
      await store.writeText(e.key, e.value);
    }
    await store.replaceAllRaw(raw);
  }
}
