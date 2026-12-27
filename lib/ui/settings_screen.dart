import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/backup.dart';
import '../core/store.dart';
import '../core/updater.dart';
import 'appearance_screen.dart';
import 'nav_bar.dart';
import 'theme.dart';

/// Theme, zoom, reader style, update channel, update check and backup. Opened from the home
/// screen's top bar.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.onDataChanged});

  /// Called after a backup restore replaced all data.
  final VoidCallback? onDataChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final store = Store.instance;
    return Scaffold(
      key: Eink.themeKey(context),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const TopBar(title: '설정'),
            Expanded(
              // Scrolls only if the rows do not fit (large 화면 배율), without fling.
              child: StillScroll(
                child: Column(
                  children: [
                    SettingRow(
                      '테마',
                      trailing: Segmented<bool>(
                        options: const {false: '라이트', true: '다크'},
                        value: darkMode.value,
                        onChanged: (dark) {
                          darkMode.value = dark;
                          store.setDark(dark);
                        },
                      ),
                    ),
                    SettingRow('화면 배율', subtitle: '아이콘, 버튼, 글자 전체', trailing: SettingStepper(uiScale, NumSetting.uiScale, () => setState(() {}))),
                    SettingRow(
                      '본문 스타일',
                      subtitle: '글자 크기, 글꼴, 간격, 여백',
                      icon: Icons.text_fields,
                      onTap: () => pushPlain<void>(context, const AppearanceScreen()),
                    ),
                    _section('기타'),
                    SettingRow(
                      '업데이트 채널',
                      subtitle: '테스트 채널은 미리 보기 빌드를 받습니다.',
                      trailing: Segmented<bool>(
                        options: const {false: '안정', true: '테스트'},
                        value: store.testChannel,
                        onChanged: (test) async {
                          await store.setTestChannel(test);
                          setState(() {});
                        },
                      ),
                    ),
                    SettingRow('업데이트 확인', icon: Icons.system_update_alt, onTap: () => showPlain<void>(context, (_) => const UpdateDialog())),
                    SettingRow(
                      '백업 / 복원',
                      icon: Icons.save,
                      onTap: () async {
                        final restored = await showPlain<bool>(context, (_) => const _BackupDialog());
                        if (restored != true) return;
                        loadSettings();
                        widget.onDataChanged?.call();
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
              ),
            ),
            const NavBar(),
          ],
        ),
      ),
    );
  }

  Widget _section(String title) => Container(
        alignment: Alignment.bottomLeft,
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        decoration: BoxDecoration(border: Border(bottom: Eink.hairline(context))),
        child: Text(title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

/// Checks for a new version once at launch, quietly, and downloads it unless
/// the network is metered. The dialog then opens on the home screen, never
/// over an article; a failed check (offline) says nothing.
Future<void> checkUpdateOnLaunch(BuildContext? Function() context) async {
  try {
    final info = await Updater.check(testChannel: Store.instance.testChannel);
    if (!info.available) return await Updater.clearDownloads();
    if (info.canInstall && info.apkUrl != null && !await Updater.metered()) {
      try {
        await Updater.download(info);
      } catch (_) {
        // 설치 in the dialog tries again.
      }
    }
    await _untilHome(context);
    final c = context();
    if (c != null && c.mounted) await showPlain<void>(c, (_) => UpdateDialog(found: info));
  } catch (_) {
    // Offline or GitHub down; 설정 > 업데이트 확인 shows the error.
  }
}

/// Completes when the home screen is the one showing.
Future<void> _untilHome(BuildContext? Function() context) async {
  bool away() {
    final c = context();
    return c != null && c.mounted && Navigator.of(c).canPop();
  }

  while (away()) {
    final moved = Completer<void>();
    void listener() {
      if (!moved.isCompleted) moved.complete();
    }

    NavHistory.instance.addListener(listener);
    await moved.future;
    NavHistory.instance.removeListener(listener);
    // The pop that notified is still in progress.
    await WidgetsBinding.instance.endOfFrame;
  }
}

class UpdateDialog extends StatefulWidget {
  /// [found]: a result already fetched (launch check), shown without asking.
  const UpdateDialog({super.key, this.found});
  final UpdateInfo? found;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  final bool _test = Store.instance.testChannel;
  bool _busy = false;
  String? _error;
  late UpdateInfo? _info = widget.found;

  /// What the install is doing, shown in place of the buttons' hint.
  String? _step;

  Future<void> _install(UpdateInfo info) async {
    void step(String? s) {
      if (mounted && s != _step) setState(() => _step = s);
    }

    setState(() {
      _busy = true;
      _error = null;
      _step = '받는 중...';
    });
    try {
      // In steps of 10%: every change redraws the e-ink panel.
      final apk = await Updater.download(info, onProgress: (p) => step('받는 중... ${(p * 10).floor() * 10}%'));
      if (!mounted) return; // closed meanwhile; the APK stays for next time
      step('설치 중...');
      await Updater.install(apk);
    } catch (e) {
      if (mounted) setState(() => _error = ErrorBox.describe(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _step = null;
        });
      }
    }
  }

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final info = await Updater.check(testChannel: _test);
      if (mounted) setState(() => _info = info);
    } catch (e) {
      if (mounted) setState(() => _error = ErrorBox.describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final body = Theme.of(context).textTheme.bodyMedium;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DialogTitle('업데이트'),
        // Stable users never see channels; the choice is in 설정.
        if (_test) ...[Text('테스트 채널', style: Theme.of(context).textTheme.titleSmall), const SizedBox(height: 8)],
        if (_busy && _step == null) Text('확인 중...', style: body),
        if (_error != null) Text(_error!, style: body),
        if (info != null) ...[
          Text('현재 버전  ${info.current}', style: body),
          Text('최신 버전  ${info.latest}', style: body),
          const SizedBox(height: 8),
          Text(info.available ? '새 버전이 있습니다.' : '최신 버전입니다.', style: Theme.of(context).textTheme.titleSmall),
          if (info.available && info.canInstall) ...[
            const SizedBox(height: 8),
            Text(_step ?? '설치하면 앱이 닫힙니다. 설치 후 다시 열어 주세요.', style: body),
          ],
        ],
        DialogActions([
          PlainButton('닫기', () => Navigator.pop(context)),
          PlainButton('확인', _busy ? null : _check, filled: info == null || !info.available),
          if (info != null && info.available && info.apkUrl != null)
            if (info.canInstall)
              PlainButton('설치', _busy ? null : () => _install(info), filled: true, icon: Icons.system_update_alt)
            else
              // A debug build cannot be replaced; the release installs beside it.
              PlainButton('새 버전 받기', () => launchUrl(Uri.parse(info.apkUrl!), mode: LaunchMode.externalApplication),
                  filled: true, icon: Icons.download),
        ]),
      ],
    );
  }
}

class _BackupDialog extends StatefulWidget {
  const _BackupDialog();
  @override
  State<_BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<_BackupDialog> {
  String? _status;
  bool _confirmRestore = false;

  Future<void> _export() async {
    try {
      final bytes = utf8.encode(await Backup.create());
      final stamp = DateTime.now().toIso8601String().substring(0, 10);
      final path = await FilePicker.saveFile(fileName: 'ArticleReader-backup-$stamp.json', bytes: bytes);
      setState(() => _status = path == null ? '취소했습니다.' : '백업을 저장했습니다.');
    } catch (e) {
      setState(() => _status = '백업 실패: $e');
    }
  }

  Future<void> _import() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.any);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      await Backup.restore(utf8.decode(bytes));
      if (mounted) Navigator.pop(context, true);
    } on FormatException {
      setState(() {
        _confirmRestore = false;
        _status = '올바른 백업 파일이 아닙니다.';
      });
    } catch (e) {
      setState(() {
        _confirmRestore = false;
        _status = '복원 실패: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = Theme.of(context).textTheme.bodyMedium;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DialogTitle('백업 / 복원'),
        if (_confirmRestore) ...[
          Text('복원하면 현재 데이터가 모두 지워지고 백업 파일의 내용으로 바뀝니다. 계속할까요?', style: body),
          DialogActions([PlainButton('취소', () => setState(() => _confirmRestore = false)), PlainButton('파일 선택', _import, filled: true)]),
        ] else ...[
          Text('최근 목록(TXT 내용 포함), 즐겨찾기, 읽은 위치와 설정을 JSON 파일로 저장하거나 불러옵니다.', style: body),
          if (_status != null) ...[const SizedBox(height: 12), Text(_status!, style: Theme.of(context).textTheme.titleSmall)],
          DialogActions([
            PlainButton('닫기', () => Navigator.pop(context)),
            PlainButton('가져오기', () => setState(() => _confirmRestore = true), icon: Icons.file_open),
            PlainButton('내보내기', _export, filled: true, icon: Icons.save_alt),
          ]),
        ],
      ],
    );
  }
}
