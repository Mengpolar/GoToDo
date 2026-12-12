import 'dart:io';
import 'dart:math' as math;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../state/light_controller.dart';
import '../widgets/glass_card.dart';
import 'crop_page.dart';

/// 进入清单页的自定义路由：
/// 首页其余卡片随背景渐暗逐渐淡出，聚焦卡片向顶部移动，
/// 待办清单面板从底部向上推入（需求 2 的转场动效）。
class ListEnterRoute extends PageRouteBuilder {
  ListEnterRoute({required String listId, this.onExited})
      : super(
          opaque: false,
          transitionDuration: const Duration(milliseconds: 550),
          reverseTransitionDuration: const Duration(milliseconds: 420),
          pageBuilder: (context, animation, secondary) =>
              ListPage(listId: listId, onExited: onExited),
        );

  /// 反向转场结束（卡片已回到滚筒位）时回调。
  /// 注意不能用 push 的 Future：它在 pop 发起瞬间就完成，
  /// 那时反向动画还没播，恢复原卡会与飞行卡同屏出现。
  final VoidCallback? onExited;
}

/// 可变引用盒：闭包内修改局部变量会导致类型提升失效，用它绕过
class _Ref<T> {
  _Ref(this.value);
  T value;
}

/// 清单页：卡片停留在顶部 + 待办清单面板 + 卡片编辑
class ListPage extends StatefulWidget {
  const ListPage({super.key, required this.listId, this.onExited});

  final String listId;

  /// 反向转场结束回调（见 ListEnterRoute.onExited）
  final VoidCallback? onExited;

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> {
  final TextEditingController _input = TextEditingController();
  late final LightController _light = LightController();
  Animation<double>? _subscribedAnim;
  AnimationStatus? _lastAnimStatus;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = ModalRoute.of(context)?.animation;
    if (!identical(a, _subscribedAnim)) {
      _subscribedAnim?.removeStatusListener(_onRouteAnimStatus);
      _subscribedAnim = a;
      a?.addStatusListener(_onRouteAnimStatus);
    }
  }

  void _onRouteAnimStatus(AnimationStatus s) {
    final was = _lastAnimStatus;
    _lastAnimStatus = s;
    // 仅在"反向动画播放完毕"时通知：飞行卡已回到滚筒位，首页原卡可恢复
    if (s == AnimationStatus.dismissed &&
        was == AnimationStatus.reverse &&
        mounted) {
      widget.onExited?.call();
    }
  }

  @override
  void dispose() {
    _subscribedAnim?.removeStatusListener(_onRouteAnimStatus);
    _input.dispose();
    _light.dispose();
    super.dispose();
  }

  void _submit() {
    repo.addItem(widget.listId, _input.text);
    _input.clear();
    FocusScope.of(context).unfocus();
  }

  // ---------- 卡片编辑 ----------

  Future<void> _showEditSheet(CheckList l) async {
    final cats = repo.data.categories;
    final nameCtrl = TextEditingController(text: l.name);
    final catRef = _Ref<String?>(l.categoryId);
    final coverRef = _Ref<String?>(l.coverPath);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF141419),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final catId = catRef.value;
          final c = coverRef.value;
          return Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('编辑清单',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              TextField(
                controller: nameCtrl,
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
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('未分类'),
                      selected: catId == null,
                      onSelected: (_) => setSheet(() => catRef.value = null),
                    ),
                    for (final cat in cats)
                      ChoiceChip(
                        label: Text(cat.name),
                        selected: catId == cat.id,
                        onSelected: (_) => setSheet(() => catRef.value =
                            catId == cat.id ? null : cat.id),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    '背景图',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (c != null && c.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        File(c),
                        width: 64,
                        height: 40,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            Container(width: 64, height: 40, color: Colors.black),
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => _pickCover(
                      () => coverRef.value,
                      (p) => setSheet(() => coverRef.value = p),
                    ),
                    child: Text(
                      (c == null || c.isEmpty) ? '选择图片' : '更换图片',
                    ),
                  ),
                  if (c != null && c.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        repo.updateList(widget.listId, coverPath: '');
                        setSheet(() => coverRef.value = null);
                      },
                      child: const Text('移除'),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        repo.updateList(widget.listId,
                            name: nameCtrl.text, categoryId: catRef.value);
                        Navigator.pop(ctx);
                      },
                      child: const Text('保存'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.red.shade300,
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx); // 先关编辑面板
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (dctx) => AlertDialog(
                          backgroundColor: const Color(0xFF1A1A20),
                          title: const Text('删除清单'),
                          content: Text(
                            '“${l.name}”将被删除，不可恢复。',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dctx, false),
                              child: const Text('取消'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(dctx, true),
                              child: Text(
                                '删除',
                                style:
                                    TextStyle(color: Colors.red.shade300),
                              ),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) repo.removeList(widget.listId);
                    },
                    child: const Text('删除清单'),
                  ),
                ],
              ),
            ],
          ),
        );
        },
      ),
    );
  }

  Future<void> _pickCover(
    String? Function() current,
    void Function(String path) setCover,
  ) async {
    final picker = ImagePicker();
    final x = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 92,
    );
    if (x == null || !mounted) return;
    final cropped = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => CropPage(imagePath: x.path)),
    );
    if (cropped == null || !mounted) return;
    // 清理旧封面文件
    final old = current();
    if (old != null && old.isNotEmpty && old != cropped) {
      try {
        await File(old).delete();
      } catch (_) {}
    }
    repo.updateList(widget.listId, coverPath: cropped);
    setCover(cropped);
  }

  // ---------- 构建 ----------

  @override
  Widget build(BuildContext context) {
    // 路由动画必须参与监听：否则转场不触发重建，页面会直接跳到终态
    final route = ModalRoute.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([repo, route?.animation]),
      builder: (context, _) {
        final l = repo.listById(widget.listId);
        if (l == null) {
          // 清单已被删除：退回首页
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).maybePop();
          });
          return const Scaffold(
              backgroundColor: Colors.black, body: SizedBox());
        }
        return _buildWithTransition(context, l);
      },
    );
  }

  Widget _buildWithTransition(BuildContext context, CheckList l) {
    // 转场进度：0 = 首页滚筒状态，1 = 清单页完全展开
    final routeAnim = ModalRoute.of(context)?.animation;
    final t = (routeAnim?.value ?? 1.0).clamp(0.0, 1.0);
    final cardCurve = Curves.easeOutCubic.transform(t);
    final panelCurve =
        Curves.easeOutCubic.transform(((t - 0.25) / 0.75).clamp(0.0, 1.0));

    final screenW = MediaQuery.of(context).size.width;
    final screenH = MediaQuery.of(context).size.height;
    final safeTop = MediaQuery.of(context).padding.top;
    final cardW = (screenW - 24).clamp(0.0, 380.0);
    // 与首页滚筒同一尺寸规则，保证转场起点严丝合缝
    final cardH = math.min(cardW * 0.64, screenH * 0.32);
    // 卡片起始位置 = 首页滚筒聚焦位（约 42% 屏高）
    final cardStartTop = screenH * 0.42 - cardH / 2 - safeTop;
    final panelTop = cardH + 8;
    final panelTravel = screenH - safeTop - panelTop;

    final done = l.items.where((e) => e.done).length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // 背景渐暗：首页上下卡片随之淡出
          Positioned.fill(
            child: Container(
              color: Colors.black.withValues(alpha: 0.92 * cardCurve),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(top: safeTop),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // 上移到顶部的卡片
                  Positioned(
                    left: (screenW - cardW) / 2,
                    top: cardStartTop * (1 - cardCurve),
                    width: cardW,
                    height: cardH,
                    child: GlassCard(
                      list: l,
                      light: _light,
                      categoryName: repo.categoryNameOf(l.categoryId),
                    ),
                  ),
                  // 从底部推入的清单面板
                  Positioned(
                    left: 0,
                    right: 0,
                    top: panelTop,
                    bottom: 0,
                    child: Transform.translate(
                      offset: Offset(0, (1 - panelCurve) * panelTravel),
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF111116),
                          borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(24)),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Column(
                          children: [
                            // 面板头部
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(8, 14, 8, 6),
                              child: Row(
                                children: [
                                  IconButton(
                                    onPressed: () =>
                                        Navigator.of(context).maybePop(),
                                    icon: const Icon(Icons.arrow_back_ios_new,
                                        size: 18),
                                    color:
                                        Colors.white.withValues(alpha: 0.7),
                                    tooltip: '返回',
                                  ),
                                  Expanded(
                                    child: Text(
                                      '${l.items.isEmpty ? '' : '$done/${l.items.length} 已完成 · '}${l.items.length} 项',
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.45),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => _showEditSheet(l),
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 20),
                                    color:
                                        Colors.white.withValues(alpha: 0.7),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: l.items.isEmpty
                                  ? Center(
                                      child: Text(
                                        '还没有待办，添加第一条吧',
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.35),
                                          fontSize: 14,
                                        ),
                                      ),
                                    )
                                  : ListView.builder(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                      itemCount: l.items.length,
                                      itemBuilder: (context, i) {
                                        final item = l.items[i];
                                        return Dismissible(
                                          key: ValueKey(item.id),
                                          direction:
                                              DismissDirection.endToStart,
                                          background: Container(
                                            alignment: Alignment.centerRight,
                                            padding: const EdgeInsets.only(
                                                right: 24),
                                            color: Colors.red
                                                .withValues(alpha: 0.25),
                                            child: const Icon(
                                                Icons.delete_outline,
                                                color: Colors.white70),
                                          ),
                                          onDismissed: (_) => repo.removeItem(
                                              widget.listId, item.id),
                                          child: CheckboxListTile(
                                            value: item.done,
                                            onChanged: (_) => repo.toggleItem(
                                                widget.listId, item.id),
                                            controlAffinity:
                                                ListTileControlAffinity
                                                    .leading,
                                            title: Text(
                                              item.text,
                                              style: TextStyle(
                                                color: item.done
                                                    ? Colors.white
                                                        .withValues(
                                                            alpha: 0.35)
                                                    : Colors.white
                                                        .withValues(
                                                            alpha: 0.92),
                                                fontSize: 15,
                                                decoration: item.done
                                                    ? TextDecoration.lineThrough
                                                    : TextDecoration.none,
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 8, 16, 14),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _input,
                                      onSubmitted: (_) => _submit(),
                                      decoration: InputDecoration(
                                        hintText: '添加待办…',
                                        filled: true,
                                        fillColor: Colors.white
                                            .withValues(alpha: 0.06),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          borderSide: BorderSide.none,
                                        ),
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 16),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: _submit,
                                    icon: const Icon(Icons.add_circle_outline),
                                    color:
                                        Colors.white.withValues(alpha: 0.7),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
