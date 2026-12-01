import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../state/light_controller.dart';

/// 滚筒外部控制器：供父级（筛选自动滚动等）驱动焦点
class DrumController {
  _DrumCarouselState? _state;

  void _attach(_DrumCarouselState s) => _state = s;

  void _detach(_DrumCarouselState s) {
    if (_state == s) _state = null;
  }

  void animateTo(int index) => _state?._springTo(index.toDouble());
}

/// 循环滚筒轮播（左轮弹膛式）：
/// - 卡片数 > 1 时循环滚动，聚焦卡上下的卡片缩小且边缘虚化
/// - 滚动有阈值：未达阈值回弹到最近档位，聚焦卡严格对齐中线
/// - 只有 1 张时锁死，任何拖动都回弹
class DrumCarousel extends StatefulWidget {
  const DrumCarousel({
    super.key,
    required this.count,
    required this.itemBuilder,
    required this.controller,
    required this.onFocusChanged,
    required this.onCardActivated,
    required this.dragFraction,
    this.light,
    this.centerFraction = 0.42,
  });

  /// 可见卡片数量
  final int count;

  /// (context, index, isFocused) -> 卡片内容
  final Widget Function(BuildContext, int, bool) itemBuilder;

  final DrumController controller;

  /// 焦点档位变化回调
  final ValueChanged<int> onFocusChanged;

  /// 点击聚焦卡片
  final ValueChanged<int> onCardActivated;

  /// 滚动偏移（相对最近档位，-0.5..0.5），用于按钮联动动效
  final ValueNotifier<double> dragFraction;

  /// 光照控制器（触摸降级时使用）
  final LightController? light;

  /// 滚筒中心在可用高度中的比例
  final double centerFraction;

  @override
  State<DrumCarousel> createState() => _DrumCarouselState();
}

class _DrumCarouselState extends State<DrumCarousel>
    with SingleTickerProviderStateMixin {
  static const _threshold = 0.38; // 弹膛阈值（档位比例）
  static final SpringDescription _springDesc = SpringDescription(
    mass: 1,
    stiffness: 300,
    damping: 24,
  );

  late final AnimationController _anim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 400));

  double _pos = 0; // 连续焦点位置（单位：档）
  double _pitch = 170, _cardW = 320, _cardH = 200, _centerY = 300;
  double _velEstimate = 0; // 档位单位/s
  Duration? _lastMoveTime;
  double _lastPos = 0;
  int _lastFocus = 0;
  double _dyTotal = 0;

  @override
  void initState() {
    super.initState();
    widget.controller._attach(this);
    _anim.addListener(_onAnimTick);
    _anim.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        // 动画结束：对齐最近档位
        setState(() {
          _pos = _pos.roundToDouble();
          _notifyDrag();
          _emitFocusIfChanged();
        });
      }
    });
  }

  @override
  void didUpdateWidget(DrumCarousel old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller._detach(this);
      widget.controller._attach(this);
    }
    if (old.count != widget.count) {
      // 数量变化（筛选）：焦点夹到有效范围
      if (widget.count == 0) {
        _pos = 0;
      } else {
        _pos = _pos.clamp(0.0, (widget.count - 1).toDouble());
      }
      _emitFocusIfChanged();
    }
  }

  @override
  void dispose() {
    widget.controller._detach(this);
    _anim.dispose();
    super.dispose();
  }

  int get _focus {
    final n = widget.count;
    if (n == 0) return 0;
    return ((_pos.round() % n) + n) % n;
  }

  void _onAnimTick() {
    setState(() {
      _pos = _anim.value;
      _notifyDrag();
    });
  }

  void _notifyDrag() {
    final frac = _pos - _pos.roundToDouble();
    if ((widget.dragFraction.value - frac).abs() > 0.0005) {
      widget.dragFraction.value = frac;
    }
  }

  void _emitFocusIfChanged() {
    if (_focus != _lastFocus) {
      _lastFocus = _focus;
      widget.onFocusChanged(_focus);
    }
  }

  // ---------- 手势 ----------

  void _onPanStart(DragStartDetails d) {
    _anim.stop();
    _dyTotal = 0;
    _lastMoveTime = null;
    _lastPos = _pos;
    _velEstimate = 0;
  }

  void _onPanUpdate(DragUpdateDetails d) {
    if (widget.count <= 1) {
      setState(() => _notifyDrag()); // 单卡锁死：仅回弹信号
      return;
    }
    setState(() {
      _pos -= d.delta.dy / _pitch; // 手指下滑 → 卡片下移 → 焦点上移
      // 弹膛限位：单次手势最多偏出 0.85 档
      final anchor = _pos.roundToDouble();
      _pos = anchor + ((_pos - anchor).clamp(-0.85, 0.85));
      final now = d.sourceTimeStamp;
      if (_lastMoveTime != null && now != null) {
        final dt = (now - _lastMoveTime!).inMicroseconds / 1e6;
        if (dt > 0.001) {
          final v = (_pos - _lastPos) / dt;
          _velEstimate = _velEstimate * 0.6 + v * 0.4;
        }
      }
      _lastMoveTime = now;
      _lastPos = _pos;
      _dyTotal += d.delta.dy.abs();
      _notifyDrag();
    });
    _feedTouchLight(d.globalPosition);
  }

  void _onPanEnd(DragEndDetails d) {
    if (widget.count <= 1) {
      _springTo(0); // 回到唯一的卡片
      return;
    }
    final nearest = _pos.roundToDouble();
    final frac = _pos - nearest;
    final flickVel = -d.velocity.pixelsPerSecond.dy / _pitch; // 上滑为正
    int dir = 0;
    if (frac.abs() >= _threshold) {
      dir = frac.sign.toInt();
    } else if (frac.abs() >= 0.10 &&
        frac.sign == flickVel.sign &&
        flickVel.abs() > 1.2) {
      dir = frac.sign.toInt();
    } else if (frac.abs() < _threshold && flickVel.abs() > 2.4) {
      // 快速甩动：即使位移小也换一档
      dir = flickVel.sign.toInt();
    }
    _springTo(nearest + dir, velocity: _velEstimate);
  }

  void _onTapUp(TapUpDetails d) {
    if (widget.count == 0 || _dyTotal > 8) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(d.globalPosition);
    final dx = (local.dx - box.size.width / 2).abs();
    if (dx > _cardW / 2 + 24) return;
    final frac = (local.dy - _centerY) / _pitch;
    if (frac.abs() < 0.4) {
      widget.onCardActivated(_focus);
    } else if (frac.abs() <= 1.3) {
      _springTo((_pos + frac).roundToDouble());
    }
  }

  void _feedTouchLight(Offset global) {
    final l = widget.light;
    if (l == null) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(global);
    l.setTouch(Offset(
      (local.dx / box.size.width) * 2 - 1,
      (local.dy / box.size.height) * 2 - 1,
    ));
  }

  // ---------- 动画 ----------

  void _springTo(double target, {double velocity = 0}) {
    final n = widget.count;
    if (n > 0) target = target.clamp(-1.0, (n - 1 + 1.0).toDouble());
    _anim.stop();
    final sim = SpringSimulation(_springDesc, _pos, target, velocity);
    _anim.animateWith(sim);
  }

  // ---------- 渲染 ----------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        _cardW = math.min(w - 56, 360.0);
        _cardH = math.min(_cardW * 0.64, h * 0.32);
        _pitch = _cardH * 0.80;
        _centerY = h * widget.centerFraction;

        final n = widget.count;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: _onPanStart,
          onVerticalDragUpdate: _onPanUpdate,
          onVerticalDragEnd: _onPanEnd,
          onTapUp: _onTapUp,
          child: Stack(
            clipBehavior: Clip.none,
            children: n == 0 ? [] : _buildSlots(w, n),
          ),
        );
      },
    );
  }

  List<Widget> _buildSlots(double w, int n) {
    final base = _pos.roundToDouble();
    final frac = _pos - base;
    final baseIdx = _pos.round();
    final slots = <_Slot>[];
    for (int k = -2; k <= 2; k++) {
      final p = k - frac; // 相对焦点的档位偏移
      if (n == 1 && k != 0) continue;
      final idx = ((baseIdx + k) % n + n) % n;
      slots.add(_Slot(idx, p));
    }
    // 远的先画（被聚焦卡覆盖）
    slots.sort((a, b) => b.p.abs().compareTo(a.p.abs()));

    return [
      for (final s in slots)
        if (s.p.abs() <= 1.75) _buildSlot(w, s, n),
    ];
  }

  Widget _buildSlot(double w, _Slot s, int n) {
    final t = s.p.abs();
    final scale = (1 - 0.20 * math.min(t, 2)).clamp(0.60, 1.0);
    final opacity = (1 - math.max(0.0, t - 0.55) * 0.78).clamp(0.0, 1.0);
    final sigma = math.max(0.0, t - 0.45) * 9.0;
    final isFocused = t < 0.35;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.003) // 透视
      ..translateByDouble(0.0, s.p * _pitch, 0.0, 1.0)
      ..rotateX(s.p * 0.28)
      ..scaleByDouble(scale, scale, scale, 1.0);

    Widget card = widget.itemBuilder(context, s.idx, isFocused);

    if (sigma > 0.15) {
      card = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: card,
      );
    }

    return Positioned(
      left: (w - _cardW) / 2,
      top: _centerY - _cardH / 2,
      width: _cardW,
      height: _cardH,
      child: Opacity(
        opacity: opacity,
        child: Transform(
          transform: matrix,
          alignment: Alignment.center,
          child: SizedBox(
            width: _cardW,
            height: _cardH,
            child: card,
          ),
        ),
      ),
    );
  }
}

class _Slot {
  const _Slot(this.idx, this.p);
  final int idx;
  final double p;
}
