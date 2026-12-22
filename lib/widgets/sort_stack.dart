import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

/// 排序态叠层：滚筒位置 → 堆叠成列 的逐渐变形动画。
///
/// t = 0：每张卡处于进入排序时它在滚筒中的位置（由 [focusIndex] 快照推算）；
/// t = 1：卡片叠成一列，每张只露出顶部约五分之一，其余被后面的卡覆盖。
/// 长按条目可拖动调整顺序（长按期间不退出排序态）。
class SortStackOverlay extends StatefulWidget {
  const SortStackOverlay({
    super.key,
    required this.lists,
    required this.focusIndex,
    required this.itemBuilder,
    required this.controller,
    required this.onOrderChanged,
    required this.onBackgroundTap,
  });

  /// 参与排序的清单（按当前展示顺序）
  final List<CheckList> lists;

  /// 进入排序时的滚筒焦点（在此列表中的序号）
  final int focusIndex;

  /// (context, listIndex, focused) -> 卡片内容
  final Widget Function(BuildContext, int, bool) itemBuilder;

  /// 0..1 变形进度
  final Animation<double> controller;

  /// 拖动调序完成：(from, to)
  final void Function(int from, int to) onOrderChanged;

  /// 点击非卡片区域（退出排序态）
  final VoidCallback onBackgroundTap;

  @override
  State<SortStackOverlay> createState() => _SortStackOverlayState();
}

class _SortStackOverlayState extends State<SortStackOverlay> {
  int? _dragIdx;
  double _dragDy = 0;
  double? _lastGlobalY;
  bool _dragActive = false;

  double _cardW = 320, _cardH = 200, _pitch = 160, _centerY = 300, _stripH = 40;
  double _stackTop = 0;

  double _wrapP(int i) {
    final n = widget.lists.length;
    if (n == 0) return 0;
    // Dart 的 % 恒非负：先把序号差映射到 [0, n)，再折到 (-n/2, n/2]
    double p = ((i - widget.focusIndex) % n).toDouble();
    if (p > n / 2) p -= n;
    return p;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final t = Curves.easeInOutCubic.transform(
            widget.controller.value.clamp(0.0, 1.0));
        return LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth, h = c.maxHeight;
            // 与首页滚筒同一尺寸规则
            _cardW = math.min(w - 24, 380.0);
            _cardH = math.min(_cardW * 0.64, h * 0.32);
            _pitch = _cardH * 0.80;
            _centerY = h * 0.42;
            // 堆叠条高：优先 1/4 卡高（条带越大越好抓）；列表太多时自适应压缩
            final n = widget.lists.length;
            final maxStack = h * 0.72;
            _stripH = n <= 1
                ? _cardH * 0.24
                : math.min(_cardH * 0.24, (maxStack - _cardH) / (n - 1));
            _stripH = math.max(_stripH, 24.0);
            _stackTop = _centerY -
                (n * _stripH) / 2 -
                (_cardH - _stripH) / 2; // 让整叠视觉居中

            final cards = <Widget>[];
            for (int i = 0; i < n; i++) {
              cards.add(_buildCard(context, i, t));
            }
            // 绘制顺序：过渡期按滚筒远近；排序态按序号，被拖动的卡最后画（置顶）
            final order = List.generate(n, (i) => i);
            if (t < 0.5) {
              order.sort((a, b) =>
                  _wrapP(b).abs().compareTo(_wrapP(a).abs()));
            } else if (_dragIdx != null) {
              order.remove(_dragIdx);
              order.add(_dragIdx!);
            }

            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () {
                if (!_dragActive) widget.onBackgroundTap();
              },
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final i in order) cards[i],
                  // 命中层：每张卡一个条带式长按热区（最上层卡整面可按），
                  // 与视觉分离，保证任何一张卡都能抓到
                  for (int i = 0; i < n; i++) _hitZone(i, t),
                  if (t > 0.85)
                    Positioned(
                      top: math.max(20.0, _stackTop - 36),
                      left: 0,
                      right: 0,
                      child: Opacity(
                        opacity: ((t - 0.85) / 0.15).clamp(0.0, 1.0),
                        child: Text(
                          '上下拖动卡片调整顺序',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.4),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// 卡片 i 在堆叠态的顶部 y（含拖动跟手与其他卡让位）
  double _stackYOf(int i) {
    double y = _stackTop + i * _stripH;
    if (_dragIdx != null) {
      final target = (_dragIdx! + (_dragDy / _stripH).round())
          .clamp(0, widget.lists.length - 1);
      if (i == _dragIdx) {
        y += _dragDy;
      } else if (_dragIdx! < i && i <= target) {
        y -= _stripH;
      } else if (target <= i && i < _dragIdx!) {
        y += _stripH;
      }
    }
    return y;
  }

  /// 命中区：非最上层卡是可见条带（与视觉严丝合缝，不重叠），
  /// 最上层卡整面可按。条带支持直接上下拖动排序。
  /// 注意：stackY 是卡片中心，视觉顶边 = stackY - cardH/2，热区必须对齐，
  /// 否则整体下移半张卡、条带全部落空（只能抓到顶层卡的下半区域）。
  Widget _hitZone(int i, double t) {
    if (t <= 0.95) return const SizedBox.shrink();
    final isTop = i == widget.lists.length - 1;
    final h = isTop ? _cardH : _stripH;
    return Positioned(
      left: (MediaQuery.of(context).size.width - _cardW) / 2,
      top: _stackYOf(i) - _cardH / 2,
      width: _cardW,
      height: h,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (d) => _onReorderStart(i, d.globalPosition.dy),
        onVerticalDragUpdate: _dragIdx == i ? _onReorderMove : null,
        onVerticalDragEnd: _dragIdx == i ? _onReorderEnd : null,
      ),
    );
  }

  Widget _buildCard(BuildContext context, int i, double t) {
    final p = _wrapP(i);
    // 滚筒位置（t=0）
    final drumY = _centerY + p * _pitch;
    final drumScale = (1 - 0.20 * math.min(p.abs(), 2)).clamp(0.60, 1.0);
    final drumOpacity = (1 - math.max(0.0, p.abs() - 0.55) * 0.78).clamp(0.0, 1.0);
    final drumBlur = math.max(0.0, p.abs() - 0.45) * 9.0;
    // 堆叠位置（t=1）
    final stackY = _stackYOf(i);

    final y = _lerp(drumY, stackY, t);
    final scale = _lerp(drumScale, 1.0, t);
    final opacity = _lerp(drumOpacity, 1.0, t);
    final blur = _lerp(drumBlur, 0.0, t);
    final rotX = _lerp(p * 0.28, 0.0, t);

    Widget card = widget.itemBuilder(
        context, i, t < 0.5 ? p.abs() < 0.35 : _dragIdx == i);

    // 拖动预览：被拖的卡半透明 + 虚化成"幽灵态"浮在最上层，
    // 可以透过它看到下方卡片让位滑动，插入位置一目了然
    if (_dragActive && _dragIdx == i) {
      card = Opacity(
        opacity: 0.45,
        child: ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
          child: card,
        ),
      );
    }

    if (blur > 0.15) {
      card = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: card,
      );
    }

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.003)
      ..translateByDouble(0.0, y - _cardH / 2, 0.0, 1.0)
      ..rotateX(rotX)
      ..scaleByDouble(scale, scale, scale, 1.0);

    return Positioned(
      left: (MediaQuery.of(context).size.width - _cardW) / 2,
      top: 0,
      width: _cardW,
      height: _cardH,
      child: Opacity(
        opacity: opacity,
        child: Transform(
          transform: matrix,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: _cardW,
            height: _cardH,
            child: card,
          ),
        ),
      ),
    );
  }

  void _onReorderStart(int i, double globalY) {
    HapticFeedback.mediumImpact();
    _dragActive = true;
    _dragIdx = i;
    _dragDy = 0;
    _lastGlobalY = globalY;
    setState(() {});
  }

  void _onReorderMove(DragUpdateDetails d) {
    if (_dragIdx == null || _lastGlobalY == null) return;
    // 用全局坐标累计位移：条带热区本身随卡片移动，localPosition 会形成反馈回环
    setState(() => _dragDy += d.globalPosition.dy - _lastGlobalY!);
    _lastGlobalY = d.globalPosition.dy;
  }

  void _onReorderEnd(DragEndDetails d) {
    final from = _dragIdx;
    final to = from == null
        ? null
        : (from + (_dragDy / _stripH).round()).clamp(0, widget.lists.length - 1);
    _dragActive = false;
    _dragIdx = null;
    _dragDy = 0;
    _lastGlobalY = null;
    setState(() {});
    if (from != null && to != null && from != to) {
      HapticFeedback.selectionClick();
      widget.onOrderChanged(from, to);
    }
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;
}
