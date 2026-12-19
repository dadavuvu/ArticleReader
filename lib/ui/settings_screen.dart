import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/backup.dart';
import '../core/store.dart';
import '../core/updater.dart';
import 'nav_bar.dart';
import 'theme.dart';

/// Theme, update channel, update check and backup. Opened from the home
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
                    _row(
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
                    _row(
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
                    _row('글자 크기', subtitle: '본문 글자', trailing: _stepper(textScale, store.setTextScale)),
                    _row('화면 배율', subtitle: '아이콘, 버튼, 글자 전체', trailing: _stepper(uiScale, store.setUiScale)),
                    _row('업데이트 확인', icon: Icons.system_update_alt, onTap: () => showPlain<void>(context, (_) => const _UpdateDialog())),
                    _row(
                      '백업 / 복원',
                      icon: Icons.save,
                      onTap: () async {
                        final restored = await showPlain<bool>(context, (_) => const _BackupDialog());
                        if (restored == true) widget.onDataChanged?.call();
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

  /// [-] 100% [+], in Store.scaleStep steps. Applied at once; the setting
  /// is saved and the notifier redraws the app (or the next reader page).
  Widget _stepper(ValueNotifier<double> value, Future<void> Function(double) save) {
    void change(double delta) {
      final next = double.parse((value.value + delta).clamp(Store.minScale, Store.maxScale).toStringAsFixed(1));
      if (next == value.value) return;
      value.value = next;
      save(next);
      setState(() {});
    }

    final v = value.value;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PlainIconButton(Icons.remove, '줄이기', v > Store.minScale + 0.01 ? () => change(-Store.scaleStep) : null),
        SizedBox(
          width: 56,
          child: Text('${(v * 100).round()}%', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleSmall),
        ),
        PlainIconButton(Icons.add, '키우기', v < Store.maxScale - 0.01 ? () => change(Store.scaleStep) : null),
      ],
    );
  }

  Widget _row(String title, {String? subtitle, Widget? trailing, IconData? icon, VoidCallback? onTap}) {
    final text = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(border: Border(bottom: Eink.hairline(context))),
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, color: cs.onSurface), const SizedBox(width: 16)],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.bodyLarge),
                  if (subtitle != null) Text(subtitle, style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ],
              ),
            ),
            ?trailing,
            if (onTap != null) Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog();
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  final bool _test = Store.instance.testChannel;
  bool _busy = false;
  String? _error;
  UpdateInfo? _info;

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
        if (_busy) Text('확인 중...', style: body),
        if (_error != null) Text(_error!, style: body),
        if (info != null) ...[
          Text('현재 버전  ${info.current}', style: body),
          Text('최신 버전  ${info.latest}', style: body),
          const SizedBox(height: 8),
          Text(info.available ? '새 버전이 있습니다.' : '최신 버전입니다.', style: Theme.of(context).textTheme.titleSmall),
        ],
        DialogActions([
          PlainButton('닫기', () => Navigator.pop(context)),
          PlainButton('확인', _busy ? null : _check, filled: info == null || !info.available),
          if (info != null && info.available && info.apkUrl != null)
            PlainButton(
              '새 버전 받기',
              () => launchUrl(Uri.parse(info.apkUrl!), mode: LaunchMode.externalApplication),
              filled: true,
              icon: Icons.download,
            ),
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
