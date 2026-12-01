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
  Offset? _lastLongPos;
  bool _longPressActive = false;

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
            _cardW = math.min(w - 56, 360.0);
            _cardH = math.min(_cardW * 0.64, h * 0.32);
            _pitch = _cardH * 0.80;
            _centerY = h * 0.42;
            // 堆叠条高：优先 1/5 卡高；列表太多时自适应压缩
            final n = widget.lists.length;
            final maxStack = h * 0.72;
            _stripH = n <= 1
                ? _cardH * 0.2
                : math.min(_cardH * 0.2, (maxStack - _cardH) / (n - 1));
            _stripH = math.max(_stripH, 18.0);
            _stackTop = _centerY -
                (n * _stripH) / 2 -
                (_cardH - _stripH) / 2; // 让整叠视觉居中

            final cards = <Widget>[];
            for (int i = 0; i < n; i++) {
              cards.add(_buildCard(context, i, t));
            }
            // z 序：t<0.5 按滚筒远近（远的先画），否则按序号（后面的覆盖前面）
            final order = List.generate(n, (i) => i);
            if (t < 0.5) {
              order.sort((a, b) =>
                  _wrapP(b).abs().compareTo(_wrapP(a).abs()));
            }

            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () {
                if (!_longPressActive) widget.onBackgroundTap();
              },
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final i in order) cards[i],
                ],
              ),
            );
          },
        );
      },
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
    double stackY = _stackTop + i * _stripH;
    // 拖动调序：被拖条目跟手，中间条目让位
    double shift = 0;
    if (_dragIdx != null && t > 0.9) {
      final target = (_dragIdx! + (_dragDy / _stripH).round())
          .clamp(0, widget.lists.length - 1);
      if (i == _dragIdx) {
        stackY += _dragDy;
      } else if (_dragIdx! < i && i <= target) {
        shift = -_stripH;
      } else if (target <= i && i < _dragIdx!) {
        shift = _stripH;
      }
    }
    stackY += shift;

    final y = _lerp(drumY, stackY, t);
    final scale = _lerp(drumScale, 1.0, t);
    final opacity = _lerp(drumOpacity, 1.0, t);
    final blur = _lerp(drumBlur, 0.0, t);
    final rotX = _lerp(p * 0.28, 0.0, t);

    Widget card = widget.itemBuilder(
        context, i, t < 0.5 ? p.abs() < 0.35 : _dragIdx == i);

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

    Widget node = GestureDetector(
      behavior: HitTestBehavior.opaque,
      // 长按进入拖动调序；长按期间不退出排序态
      onLongPressStart: t > 0.95 ? (d) => _onReorderStart(i) : null,
      onLongPressMoveUpdate:
          t > 0.95 && _longPressActive ? _onReorderMove : null,
      onLongPressEnd: t > 0.95 && _longPressActive ? _onReorderEnd : null,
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

    return Positioned(
      left: (MediaQuery.of(context).size.width - _cardW) / 2,
      top: 0,
      width: _cardW,
      height: _cardH,
      child: node,
    );
  }

  void _onReorderStart(int i) {
    HapticFeedback.mediumImpact();
    _longPressActive = true;
    _dragIdx = i;
    _dragDy = 0;
    setState(() {});
  }

  void _onReorderMove(LongPressMoveUpdateDetails d) {
    if (_dragIdx == null) return;
    final last = _lastLongPos ?? d.localPosition;
    setState(() => _dragDy += d.localPosition.dy - last.dy);
    _lastLongPos = d.localPosition;
  }

  void _onReorderEnd(LongPressEndDetails d) {
    final from = _dragIdx;
    final to = from == null
        ? null
        : (from + (_dragDy / _stripH).round()).clamp(0, widget.lists.length - 1);
    _longPressActive = false;
    _dragIdx = null;
    _dragDy = 0;
    _lastLongPos = null;
    setState(() {});
    if (from != null && to != null && from != to) {
      HapticFeedback.selectionClick();
      widget.onOrderChanged(from, to);
    }
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;
}
