import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backup/backup_service.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/light_controller.dart';
import '../widgets/drum_carousel.dart';
import '../widgets/glass_card.dart';
import '../widgets/sort_stack.dart';
import 'list_page.dart';
import 'settings_page.dart';

/// 首页：滚筒卡片 + 左右低调按钮 + 新建入口 + 排序/筛选
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with TickerProviderStateMixin {
  final LightController _light = LightController();
  final DrumController _drum = DrumController();
  final ValueNotifier<double> _dragFrac = ValueNotifier(0);

  /// 当前筛选的分类，null = 全部
  String? _filterCategoryId;

  /// 正在进入清单页的卡片：转场期间隐藏首页滚筒上的原卡，
  /// 避免与路由里移动的卡片同时出现（"灵魂出窍"）
  String? _hiddenListId;

  /// 滚筒当前焦点（全部列表中的序号）
  int _focusIdx = 0;

  /// 排序态
  bool _sortMode = false;
  late final AnimationController _modeT = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  )..addStatusListener((s) {
      if (s == AnimationStatus.dismissed) {
        setState(() => _sortMode = false);
      }
    });

  @override
  void initState() {
    super.initState();
    _light.start();
    _bootstrap();
  }

  /// 启动流程：全新安装时检测 Download/GoToDo 备份并询问恢复；
  /// 之后执行每天首次打开的自动备份。
  Future<void> _bootstrap() async {
    final fresh = !(await repo.hasLocalFile());
    if (fresh) {
      final bytes = await BackupService.readBackup();
      if (bytes != null && mounted) {
        final restore = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dctx) => AlertDialog(
            backgroundColor: const Color(0xFF1A1A20),
            title: const Text('检测到备份数据'),
            content: Text(
              '在 Download/GoToDo/ 中发现上次的备份，是否恢复？',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dctx, false),
                child: const Text('暂不恢复'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dctx, true),
                child: const Text('恢复'),
              ),
            ],
          ),
        );
        if (restore == true && mounted) {
          await BackupService.restoreFromBytes(bytes, repo);
        }
      }
    }
    if (repo.loaded) {
      if (mounted) await BackupService.maybeDailyBackup(repo);
    } else {
      await repo.load();
      if (mounted) await BackupService.maybeDailyBackup(repo);
    }
  }

  @override
  void dispose() {
    _light.dispose();
    _dragFrac.dispose();
    _modeT.dispose();
    super.dispose();
  }

  bool _isHidden(CheckList l) =>
      _filterCategoryId != null && l.categoryId != _filterCategoryId;

  List<CheckList> get _visible =>
      repo.data.lists.where((l) => !_isHidden(l)).toList();

  void _cycleFilter() {
    final cats = repo.data.categories;
    String? next;
    if (_filterCategoryId == null) {
      next = cats.isEmpty ? null : cats.first.id;
    } else {
      final i = cats.indexWhere((c) => c.id == _filterCategoryId);
      next = (i >= 0 && i + 1 < cats.length) ? cats[i + 1].id : null;
    }
    setState(() => _filterCategoryId = next);
    _autoScrollAfterFilter();
  }

  /// 焦点卡被筛掉 → 逐渐滚到最近的可见卡
  void _autoScrollAfterFilter() {
    final all = repo.data.lists;
    if (all.isEmpty) return;
    if (!_isHidden(all[_focusIdx.clamp(0, all.length - 1)])) return;
    final nearest = _nearestVisible(_focusIdx);
    if (nearest != null && nearest != _focusIdx) {
      _drum.animateTo(nearest);
    }
  }

  int? _nearestVisible(int from) {
    final all = repo.data.lists;
    final n = all.length;
    for (int d = 0; d < n; d++) {
      final a = ((from + d) % n + n) % n;
      if (!_isHidden(all[a])) return a;
      if (d == 0) continue;
      final b = ((from - d) % n + n) % n;
      if (!_isHidden(all[b])) return b;
    }
    return null;
  }

  String get _filterLabel => _filterCategoryId == null
      ? '全部'
      : (repo.categoryNameOf(_filterCategoryId) ?? '全部');

  // ---------- 排序态 ----------

  void _enterSort() {
    if (_visible.length < 2) return;
    HapticFeedback.mediumImpact();
    setState(() => _sortMode = true);
    _modeT.forward();
  }

  void _exitSort() {
    _modeT.reverse();
  }

  void _onOrderChanged(int from, int to) {
    final visible = _visible;
    if (from >= visible.length || to >= visible.length) return;
    final repoFrom = repo.data.lists.indexOf(visible[from]);
    final repoTo = repo.data.lists.indexOf(visible[to]);
    if (repoFrom < 0 || repoTo < 0) return;
    repo.moveList(repoFrom, repoTo);
  }

  String get _filterOrEmptyHint {
    if (repo.data.lists.isEmpty) return '';
    return '该分类下暂无清单';
  }

  // ---------- 新建 ----------

  Future<void> _showAddSheet() async {
    final cats = repo.data.categories;
    final nameCtrl = TextEditingController();
    String? catId;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: const Color(0xFF141419),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('新建清单',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                maxLength: 20,
                decoration: InputDecoration(
                  hintText: '清单名称',
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (cats.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final c in cats)
                      ChoiceChip(
                        label: Text(c.name),
                        selected: catId == c.id,
                        onSelected: (_) =>
                            setSheet(() => catId = catId == c.id ? null : c.id),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('创建'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true) {
      repo.addList(nameCtrl.text, categoryId: catId);
    }
  }

  // ---------- 构建 ----------

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([repo, _modeT]),
      builder: (context, _) {
        if (!repo.loaded) {
          return const Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: Text('载入中…', style: TextStyle(color: Colors.white38)),
            ),
          );
        }
        return _buildHome(context);
      },
    );
  }

  Widget _buildHome(BuildContext context) {
    final all = repo.data.lists;
    final inSort = _sortMode && _modeT.value > 0;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: inSort ? _buildSortStack() : _buildDrum(all),
          ),
          if (all.isEmpty) _emptyState(),
          if (all.isNotEmpty && _visible.isEmpty)
            Center(
              child: Text(
                _filterOrEmptyHint,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.35),
                  fontSize: 14,
                ),
              ),
            ),
          // 底部操作排（最上层，排序态也可点）
          _actionBar(),
        ],
      ),
    );
  }

  Widget _buildDrum(List<CheckList> all) {
    return DrumCarousel(
      count: all.length,
      light: _light,
      controller: _drum,
      dragFraction: _dragFrac,
      onFocusChanged: (i) => _focusIdx = i,
      onCardActivated: (i) {
        final l = all[i];
        if (_isHidden(l)) return; // 被筛掉的空位不可点
        setState(() => _hiddenListId = l.id);
        Navigator.of(context)
            .push(ListEnterRoute(listId: l.id))
            .whenComplete(() {
          // 路由完全关闭（含反向动画结束后）恢复原卡
          if (mounted) setState(() => _hiddenListId = null);
        });
      },
      itemBuilder: (context, i, focused) {
        final l = all[i];
        final hidden = _isHidden(l) || l.id == _hiddenListId;
        // 被筛掉的卡片逐渐淡出，恢复的逐渐淡入
        Widget card = GlassCard(
          list: l,
          light: _light,
          categoryName: repo.categoryNameOf(l.categoryId),
        );
        return AnimatedOpacity(
          opacity: hidden ? 0 : 1,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          child: IgnorePointer(ignoring: hidden, child: card),
        );
      },
    );
  }

  Widget _buildSortStack() {
    return SortStackOverlay(
      lists: _visible,
      focusIndex: _focusIdx.clamp(0, math.max(0, _visible.length - 1)),
      controller: _modeT,
      onOrderChanged: _onOrderChanged,
      onBackgroundTap: _exitSort,
      itemBuilder: (context, i, focused) {
        final l = _visible[i];
        return GlassCard(
          list: l,
          light: _light,
          categoryName: repo.categoryNameOf(l.categoryId),
        );
      },
    );
  }

  /// 底部操作排：设置 / 排序 / 筛选 / 添加，一排放右侧。
  /// 拖动滚筒时整排下移并虚化，停止后恢复。
  Widget _actionBar() {
    return Positioned(
      right: 20,
      bottom: 28,
      child: ValueListenableBuilder<double>(
        valueListenable: _dragFrac,
        builder: (context, f, _) {
          final m = f.abs().clamp(0.0, 0.9);
          final opacity = (1.0 - m * 1.35).clamp(0.0, 1.0) * 0.9;
          Widget row = Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _circleButton(
                icon: Icons.settings_outlined,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SettingsPage()),
                ),
              ),
              const SizedBox(width: 12),
              _circleButton(
                icon: Icons.swap_vert,
                onTap: _sortMode ? _exitSort : _enterSort,
                active: _sortMode,
              ),
              const SizedBox(width: 12),
              _circleButton(
                icon: Icons.filter_list,
                label: _filterLabel,
                onTap: _sortMode ? null : _cycleFilter,
                dimmed: _sortMode,
              ),
              const SizedBox(width: 14),
              _addButton(dimmed: _sortMode),
            ],
          );
          Widget shifted = Transform.translate(
            offset: Offset(0, m * 34),
            child: Opacity(opacity: opacity, child: row),
          );
          // 不用 ImageFiltered 模糊：模糊半径随拖动变化会导致图层边界呼吸抖动，
          // 用更陡的透明度渐隐表达"虚化"即可
          return shifted;
        },
      ),
    );
  }

  Widget _circleButton({
    required IconData icon,
    required VoidCallback? onTap,
    String? label,
    bool active = false,
    bool dimmed = false,
  }) {
    Widget btn = GestureDetector(
      onTap: onTap,
      child: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active
              ? Colors.white.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.06),
          border: Border.all(
            color: Colors.white.withValues(alpha: active ? 0.32 : 0.10),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 20, color: Colors.white.withValues(alpha: 0.60)),
            if (label != null)
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.40),
                  fontSize: 9,
                ),
              ),
          ],
        ),
      ),
    );
    if (dimmed) {
      btn = IgnorePointer(child: Opacity(opacity: 0.35, child: btn));
    }
    return btn;
  }

  Widget _addButton({bool dimmed = false}) {
    Widget btn = GestureDetector(
      onTap: _showAddSheet,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.08),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Icon(Icons.add,
            size: 26, color: Colors.white.withValues(alpha: 0.75)),
      ),
    );
    if (dimmed) {
      btn = IgnorePointer(child: Opacity(opacity: 0.35, child: btn));
    }
    return btn;
  }

  Widget _emptyState() {
    return Center(
      child: GestureDetector(
        onTap: _showAddSheet,
        child: Container(
          width: 230,
          height: 130,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 1.2,
            ),
            color: Colors.white.withValues(alpha: 0.03),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add,
                  size: 30, color: Colors.white.withValues(alpha: 0.6)),
              const SizedBox(height: 6),
              Text(
                '新建清单',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
