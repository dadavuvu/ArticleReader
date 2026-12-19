import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'models.dart';

class UpdateInfo {
  final String current;
  final String latest;
  final bool available;
  final String? apkUrl;
  const UpdateInfo(this.current, this.latest, this.available, this.apkUrl);
}

/// Update check against GitHub releases.
class Updater {
  Updater._();

  static const _releasesUrl = 'https://api.github.com/repos/dadavuvu/ArticleReader/releases?per_page=100';

  static Future<UpdateInfo> check({required bool testChannel}) async {
    final Response<dynamic> res;
    try {
      res = await Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        validateStatus: (_) => true,
        headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'ArticleReader'},
      )).get<dynamic>(_releasesUrl);
    } on DioException {
      throw const ScrapeException('NETWORK');
    }
    if (res.statusCode != 200 || res.data is! List) throw ScrapeException('GITHUB_${res.statusCode}');

    final releases = [
      for (final r in res.data as List)
        if (r is Map && r['draft'] != true) r,
    ];
    final release = releases.cast<Map?>().firstWhere(
          (r) => testChannel || r!['prerelease'] != true,
          orElse: () => null,
        );
    if (release == null) throw const ScrapeException('NO_RELEASE');

    String? apk;
    for (final a in (release['assets'] as List? ?? const [])) {
      final name = '${a['name']}';
      if (name.endsWith('.apk') && !name.contains('unsigned')) {
        apk = '${a['browser_download_url']}';
        break;
      }
    }
    final current = (await PackageInfo.fromPlatform()).version;
    final latest = '${release['tag_name']}';
    return UpdateInfo(current, latest, isNewer(latest, current), apk);
  }

  /// Tags look like `v1.0602`, `v.1.0601` or `v1.07`. The part after the
  /// first dot is a decimal fraction ("07" > "0602"), not an integer.
  static bool isNewer(String a, String b) => compare(a, b) > 0;

  static int compare(String a, String b) {
    List<String> parts(String v) => v.replaceFirst(RegExp(r'^[vV]\.?'), '').split('.');
    final pa = parts(a), pb = parts(b);
    final major = (int.tryParse(pa[0]) ?? 0).compareTo(int.tryParse(pb[0]) ?? 0);
    if (major != 0) return major;
    final n = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 1; i < n; i++) {
      final x = i < pa.length ? pa[i] : '';
      final y = i < pb.length ? pb[i] : '';
      final w = x.length > y.length ? x.length : y.length;
      final c = x.padRight(w, '0').compareTo(y.padRight(w, '0'));
      if (c != 0) return c;
    }
    return 0;
  }
}
