import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../backup/backup_service.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../update/update_service.dart';

/// 设置页：备份管理 / 分类管理 / 关于
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

enum _UpdatePhase { idle, checking, available, downloading }

class _SettingsPageState extends State<SettingsPage> {
  bool _exporting = false;
  bool _restoring = false;

  /// 当前版本号（从 packageInfo 读取，避免随提交过期）
  String _versionLabel = '';

  // ---------- 应用更新 ----------

  _UpdatePhase _updatePhase = _UpdatePhase.idle;
  String? _newVersion;
  String? _apkUrl;
  double _progress = 0;

  String get _updateLabel {
    switch (_updatePhase) {
      case _UpdatePhase.checking:
        return '检查中…';
      case _UpdatePhase.available:
        return '下载 v$_newVersion';
      case _UpdatePhase.downloading:
        return '${(_progress * 100).toStringAsFixed(0)}%';
      case _UpdatePhase.idle:
        return '检查更新';
    }
  }

  /// 检查 GitHub Releases 上的新版本
  Future<void> _checkUpdate() async {
    if (_updatePhase == _UpdatePhase.checking ||
        _updatePhase == _UpdatePhase.downloading) {
      return;
    }
    setState(() => _updatePhase = _UpdatePhase.checking);
    final cur = _versionLabel.isNotEmpty
        ? _versionLabel.substring(1)
        : await UpdateService.currentVersion();
    final info = await UpdateService.checkForUpdate(
        cur.isEmpty ? '0.0.0' : cur);
    if (!mounted) return;
    if (info == null) {
      setState(() => _updatePhase = _UpdatePhase.idle);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('已是最新版本'),
        backgroundColor: Color(0xFF1E3A2F),
      ));
    } else {
      setState(() {
        _newVersion = info.version;
        _apkUrl = info.apkUrl;
        _updatePhase = _UpdatePhase.available;
      });
    }
  }

  /// 下载新版本 APK 并拉起系统安装器
  Future<void> _downloadUpdate() async {
    final url = _apkUrl;
    if (url == null) return;
    setState(() {
      _updatePhase = _UpdatePhase.downloading;
      _progress = 0;
    });
    final ok = await UpdateService.downloadAndInstall(url, (p) {
      if (p >= 0 && mounted) setState(() => _progress = p);
    });
    if (!mounted) return;
    if (!ok) {
      setState(() => _updatePhase = _UpdatePhase.available);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('下载失败，请重试'),
        backgroundColor: Color(0xFF3A1E1E),
      ));
    }
    // 成功时系统安装器已弹出，界面保持在下载完成态即可
  }

  @override
  void initState() {
    super.initState();
    // 测试环境等平台通道不可用时不阻塞界面
    PackageInfo.fromPlatform()
        .timeout(const Duration(seconds: 2))
        .then((i) {
          if (mounted) setState(() => _versionLabel = 'v${i.version}');
        })
        .catchError((Object _) {});
  }

  String get _lastBackupText {
    final t = repo.data.lastBackupAt;
    if (t == null) return '从未导出';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _exportNow() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final ok = await BackupService.exportNow(repo);
    if (!mounted) return;
    setState(() => _exporting = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? '已导出到 Download/GoToDo/' : '导出失败，请重试'),
        backgroundColor: ok ? const Color(0xFF1E3A2F) : const Color(0xFF3A1E1E),
      ),
    );
  }

  /// 手动从备份恢复（覆盖当前数据）
  Future<void> _restoreFromBackup() async {
    if (_restoring) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('从备份恢复'),
        content: Text(
          '将用 Download/GoToDo/ 中的备份覆盖当前全部数据，继续吗？',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dctx, true),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _restoring = true);
    final bytes = await BackupService.readBackup();
    final done = bytes != null && await BackupService.restoreFromBytes(bytes, repo);
    if (!mounted) return;
    setState(() => _restoring = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(done ? '已从备份恢复' : '没有可用的备份或恢复失败'),
        backgroundColor: done ? const Color(0xFF1E3A2F) : const Color(0xFF3A1E1E),
      ),
    );
  }

  // ---------- 分类管理 ----------

  Future<String?> _promptText(String title, String? initial) {
    final ctrl = TextEditingController(text: initial ?? '');
    return showDialog<String>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 12,
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.06),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dctx, ctrl.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Future<void> _addCategory() async {
    final name = await _promptText('新建分类', null);
    if (name != null && name.isNotEmpty) repo.addCategory(name);
  }

  Future<void> _renameCategory(Category c) async {
    final name = await _promptText('重命名分类', c.name);
    if (name != null && name.isNotEmpty) repo.renameCategory(c.id, name);
  }

  Future<void> _deleteCategory(Category c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        title: const Text('删除分类'),
        content: Text(
          '“${c.name}”将被删除，该分类下的清单会回到未分类。',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dctx, true),
            child: Text('删除', style: TextStyle(color: Colors.red.shade300)),
          ),
        ],
      ),
    );
    if (ok == true) repo.removeCategory(c.id);
  }

  // ---------- 构建 ----------

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: repo,
      builder: (context, _) {
        final cats = repo.data.categories;
        return Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_ios_new, size: 20),
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      '设置',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _sectionTitle('备份'),
                _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '最近导出：$_lastBackupText',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.75),
                              fontSize: 14,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: _exporting ? null : _exportNow,
                            child: _exporting
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const Text('立即导出'),
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: _restoring ? null : _restoreFromBackup,
                        child: const Text('从备份恢复'),
                      ),
                      Text(
                        '备份文件：Download/GoToDo/GoToDo-backup.json（仅保留最新一份）\n每天首次打开 App 时自动备份',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.35),
                          fontSize: 11.5,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _sectionTitle('分类'),
                _card(
                  Column(
                    children: [
                      if (cats.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '还没有分类，新建后可用于筛选卡片',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.35),
                                fontSize: 13,
                              ),
                            ),
                          ),
                        )
                      else
                        for (final c in cats)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              c.name,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.88),
                                fontSize: 14.5,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined,
                                      size: 18),
                                  color: Colors.white.withValues(alpha: 0.55),
                                  onPressed: () => _renameCategory(c),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18),
                                  color: Colors.white.withValues(alpha: 0.55),
                                  onPressed: () => _deleteCategory(c),
                                ),
                              ],
                            ),
                          ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _addCategory,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('新建分类'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _sectionTitle('关于'),
                _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'GoToDo$_versionLabel',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: (_updatePhase == _UpdatePhase.checking ||
                                    _updatePhase == _UpdatePhase.downloading)
                                ? null
                                : (_updatePhase == _UpdatePhase.available
                                    ? _downloadUpdate
                                    : _checkUpdate),
                            child: Text(_updateLabel),
                          ),
                        ],
                      ),
                      if (_updatePhase == _UpdatePhase.downloading)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: LinearProgressIndicator(
                            value: _progress > 0 ? _progress : null,
                            minHeight: 3,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        '数据仅保存在本地与你的备份目录\ngithub.com/Mengpolar/GoToDo',
                        style: TextStyle(
                          color: Color(0x59FFFFFF),
                          fontSize: 11.5,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 30),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 4),
        child: Text(
          t,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.4),
            fontSize: 12,
            letterSpacing: 1,
          ),
        ),
      );

  Widget _card(Widget child) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF141419),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: child,
      );
}
