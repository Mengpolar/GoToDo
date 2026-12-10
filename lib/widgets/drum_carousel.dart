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

  void animateTo(int index) => _state?._springToNearest(index);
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
  static final SpringDescription _springDesc = SpringDescription(
    mass: 1,
    stiffness: 300,
    damping: 24,
  );

  // 无界控制器：_pos 范围是 0..n-1，不能用默认 [0,1] 边界的普通构造器
  // （默认 upperBound=1 会把位置钳死在第 2 张，永远滚不到后面的卡）
  late final AnimationController _anim = AnimationController.unbounded(vsync: this);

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
        // 动画结束：对齐最近档位并归一化回 [0, n)，
        // 渲染层按模循环，归一化不改变视觉焦点
        setState(() {
          final n = widget.count;
          _pos = _pos.roundToDouble();
          if (n > 0) _pos = ((_pos.round() % n) + n) % n.toDouble();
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
    // 打断弹簧/甩动动画，位置保持在当前点，随后跟随手指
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
    final dir = v.sign;
    // 动量距离随速度增长；但小列表要封顶——否则惯性会绕过整圈，
    // 把相邻的卡"吞"掉（3 张卡时甩向第 3 张却停回第 1/2 张的根因）
    final cap = 0.45 + math.max(0, widget.count - 3) * 0.5;
    final travel = math.min(v.abs() * 0.22, cap);
    var target = (_pos + dir * travel).roundToDouble();
    // 轻甩换档：低速但方向明确的释放至少前进到相邻卡
    final anchor = _pos.roundToDouble();
    final frac = _pos - anchor;
    if (v.abs() >= 1.0 && frac.sign == v.sign && frac.abs() >= 0.10) {
      final next = anchor + v.sign;
      if ((next - _pos).abs() > (target - _pos).abs()) target = next;
    }
    // 弹簧初速：随距离限幅，避免远距离小目标被高速冲过头
    final dist = (target - _pos).abs();
    var vs = v.clamp(-12.0, 12.0);
    final vMax = dist * 6 + 1.5;
    if (vs.abs() > vMax) vs = vMax * v.sign;
    _springTo(target, velocity: vs);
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

  /// 弹簧到指定档位。目标不做范围钳制——_pos 是连续值可越过 n，
  /// 渲染层按模循环显示（否则滚过一圈后会被钳回起点，无法继续循环）
  void _springTo(double target, {double velocity = 0}) {
    _anim.stop();
    final sim = SpringSimulation(_springDesc, _pos, target, velocity);
    _anim.animateWith(sim);
  }

  /// 弹簧到档位 [index]（0..n-1），从当前位置取循环意义上最近的方向
  void _springToNearest(int index) {
    final n = widget.count;
    if (n <= 0) return;
    double d = ((index - _pos) % n).toDouble();
    if (d > n / 2) d -= n;
    if (d < -n / 2) d += n;
    _springTo(_pos + d);
  }

  // ---------- 渲染 ----------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        // 左右按钮已移至底部操作排，两侧留白收窄让卡片更大
        _cardW = math.min(w - 24, 380.0);
        _cardH = math.min(_cardW * 0.64, h * 0.32);
        _pitch = _cardH * 0.80;
        _centerY = h * widget.centerFraction;

        final n = widget.count;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: _onPanStart,
          onVerticalDragUpdate: _onPanUpdate,
          onVerticalDragEnd: _onPanEnd,
          onTapDown: (_) => _dyTotal = 0, // 每次按下清零，否则拖过之后点击会被误判为拖动余波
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

    // 聚焦卡随陀螺仪方向轻微倾斜（约 ±10°），配合光照增强立体感
    final l = widget.light;
    if (isFocused && l != null) {
      content = AnimatedBuilder(
        animation: l,
        builder: (context, _) {
          final lt = l.light;
          final m = baseMatrix()
            ..rotateY(lt.dx.clamp(-1.0, 1.0) * 0.17)
            ..rotateX(-lt.dy.clamp(-1.0, 1.0) * 0.17);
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
