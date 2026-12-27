import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'models.dart';

class UpdateInfo {
  final String current;
  final String latest;
  final bool available;
  final String? apkUrl;

  /// Bytes of the APK as GitHub reports them, 0 if unknown.
  final int apkSize;

  /// False for a debug-key build: its application id differs from the released
  /// one, so a release cannot replace it.
  final bool canInstall;
  const UpdateInfo(this.current, this.latest, this.available, this.apkUrl, {this.apkSize = 0, this.canInstall = true});
}

/// Update check against GitHub releases, download and install.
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
    var size = 0;
    for (final a in (release['assets'] as List? ?? const [])) {
      final name = '${a['name']}';
      if (name.endsWith('.apk') && !name.contains('unsigned')) {
        apk = '${a['browser_download_url']}';
        size = a['size'] is int ? a['size'] as int : 0;
        break;
      }
    }
    final package = await PackageInfo.fromPlatform();
    final current = package.version;
    final latest = '${release['tag_name']}';
    return UpdateInfo(current, latest, isNewer(latest, current), apk,
        apkSize: size, canInstall: !package.packageName.endsWith('.debug'));
  }

  static const _channel = MethodChannel('articlereader/update');

  /// Replaces the network in tests.
  @visibleForTesting
  static HttpClientAdapter? downloadAdapter;

  static Future<Directory> _dir() async => Directory('${(await getTemporaryDirectory()).path}/updates');

  /// Deletes downloaded APKs, for when the app is up to date.
  static Future<void> clearDownloads() async {
    final dir = await _dir();
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// The download in progress, shared by the launch check and the dialog.
  static Future<File>? _running;
  static void Function(double)? _onProgress;

  /// The APK of [info] in the cache directory, downloaded unless it is there
  /// already. [onProgress] gets 0 to 1. Throws DOWNLOAD_FAILED.
  static Future<File> download(UpdateInfo info, {void Function(double)? onProgress}) {
    _onProgress = onProgress;
    return _running ??= _download(info).whenComplete(() => _running = null);
  }

  static Future<File> _download(UpdateInfo info) async {
    try {
      final dir = await _dir();
      final apk = File('${dir.path}/${info.latest.replaceAll(RegExp(r'[^\w.-]'), '_')}.apk');
      // Only complete files get this name, see the rename below.
      if (await apk.exists() && (info.apkSize == 0 || await apk.length() == info.apkSize)) return apk;
      await clearDownloads(); // older versions
      await dir.create(recursive: true);
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 30), // between chunks
        headers: {'User-Agent': 'ArticleReader'},
      ));
      final adapter = downloadAdapter;
      if (adapter != null) dio.httpClientAdapter = adapter;
      final part = File('${apk.path}.part');
      await dio.download(info.apkUrl!, part.path, onReceiveProgress: (got, total) {
        final all = total > 0 ? total : info.apkSize;
        if (all > 0) _onProgress?.call((got / all).clamp(0.0, 1.0));
      });
      if (info.apkSize > 0 && await part.length() != info.apkSize) throw const ScrapeException('DOWNLOAD_FAILED');
      return await part.rename(apk.path);
    } catch (_) {
      throw const ScrapeException('DOWNLOAD_FAILED');
    }
  }

  /// Whether the network bills by volume (mobile data). True if unknown.
  static Future<bool> metered() async {
    try {
      return await _channel.invokeMethod<bool>('metered') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Hands [apk] to Android. On Android 12 and later the app is replaced, and
  /// so closed, without a prompt; otherwise this returns once Android's own
  /// confirmation is on screen. Throws INSTALL_FAILED.
  static Future<void> install(File apk) async {
    try {
      await _channel.invokeMethod<void>('install', {'path': apk.path});
    } on PlatformException catch (e) {
      throw ScrapeException('INSTALL_FAILED', e.message);
    }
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
