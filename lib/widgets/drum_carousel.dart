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
  static const _coastVel = 2.2; // 进入惯性滑行的速度下限（档/s）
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
  bool _coasting = false; // 当前为惯性滑行（触摸可打断）

  @override
  void initState() {
    super.initState();
    widget.controller._attach(this);
    _anim.addListener(_onAnimTick);
    _anim.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        if (_coasting) {
          // 惯性衰减到吸附阈值：平滑弹簧到最近档位
          _coasting = false;
          _springTo(_pos.roundToDouble());
        } else {
          // 弹簧结束：对齐最近档位
          setState(() {
            _pos = _pos.roundToDouble();
            _notifyDrag();
            _emitFocusIfChanged();
          });
        }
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
    // 滑行经过每张卡时同步焦点，供排序快照/筛选联动使用
    _emitFocusIfChanged();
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
    // 打断惯性滑行/弹簧，位置保持在当前点，随后跟随手指
    _coasting = false;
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
    // 甩动速度（档/s，上滑为正）：瞬时速度为主，EMA 兜底
    final flick = -d.velocity.pixelsPerSecond.dy / _pitch;
    final v = flick.abs() >= 0.8 ? flick : _velEstimate;
    final anchor = _pos.roundToDouble();
    final frac = _pos - anchor;
    if (v.abs() >= _coastVel) {
      // 快速甩动：惯性滑行数档后减速吸附（触摸可打断）
      _coast(v);
    } else if (v.abs() >= 1.0 && frac.sign == v.sign && frac.abs() >= 0.10) {
      // 轻甩：同向小位移 + 足够速度 → 前进一档
      _springTo(anchor + v.sign, velocity: v);
    } else {
      // 就近吸附：未达档位回弹到最近的卡片
      _springTo(anchor, velocity: v);
    }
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

  /// 惯性滑行：速度指数衰减，低于吸附速度后弹簧就近对齐
  void _coast(double v) {
    _coasting = true;
    _anim.stop();
    _anim.animateWith(_CoastSimulation(_pos, v.clamp(-24.0, 24.0)));
  }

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

    Matrix4 baseMatrix() {
      return Matrix4.identity()
        ..setEntry(3, 2, 0.003) // 透视
        ..translateByDouble(0.0, s.p * _pitch, 0.0, 1.0)
        ..rotateX(s.p * 0.28)
        ..scaleByDouble(scale, scale, scale, 1.0);
    }

    Widget card = widget.itemBuilder(context, s.idx, isFocused);

    if (sigma > 0.15) {
      card = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: card,
      );
    }

    Widget content = Transform(
      transform: baseMatrix(),
      alignment: Alignment.center,
      child: SizedBox(width: _cardW, height: _cardH, child: card),
    );

    // 聚焦卡随陀螺仪方向轻微倾斜（约 ±5°），配合整面光照增强立体感
    final l = widget.light;
    if (isFocused && l != null) {
      content = AnimatedBuilder(
        animation: l,
        builder: (context, _) {
          final lt = l.light;
          final m = baseMatrix()
            ..rotateY(lt.dx.clamp(-1.0, 1.0) * 0.09)
            ..rotateX(-lt.dy.clamp(-1.0, 1.0) * 0.09);
          return Transform(
            transform: m,
            alignment: Alignment.center,
            child: SizedBox(width: _cardW, height: _cardH, child: card),
          );
        },
      );
    }

    return Positioned(
      left: (w - _cardW) / 2,
      top: _centerY - _cardH / 2,
      width: _cardW,
      height: _cardH,
      child: Opacity(opacity: opacity, child: content),
    );
  }
}

class _Slot {
  const _Slot(this.idx, this.p);
  final int idx;
  final double p;
}

/// 惯性滑行模拟：v(t) = v0·e^(-kt)，x(t) = x0 + v0/k·(1-e^(-kt))；
/// 速度低于吸附阈值即结束，由弹簧接管对齐。
class _CoastSimulation extends Simulation {
  _CoastSimulation(this.x0, this.v0);

  final double x0;
  final double v0;

  /// 摩擦系数（越大停得越快）
  final double k = 3.0;
  static const _snapVel = 1.6;

  @override
  double x(double t) => x0 + v0 / k * (1 - math.exp(-k * t));

  @override
  double dx(double t) => v0 * math.exp(-k * t);

  @override
  bool isDone(double t) => dx(t).abs() < _snapVel;
}
