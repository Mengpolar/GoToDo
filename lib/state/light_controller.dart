import 'dart:async';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// 全局光照控制器。
///
/// 陀螺仪/加速度计给出设备倾斜角度 → 卡片玻璃高光位置随之移动；
/// 无传感器数据时（模拟器/Web）降级为跟随触摸位置。
class LightController extends ChangeNotifier {
  StreamSubscription<AccelerometerEvent>? _sub;
  bool _sensorAlive = false;

  Offset _light = Offset.zero; // 传感器平滑后的光照偏移 -1..1
  Offset _touch = Offset.zero; // 触摸降级方案
  bool _hasTouch = false;

  /// 当前光照偏移，x/y 归一化到 -1..1
  Offset get light {
    if (_sensorAlive) return _light;
    if (_hasTouch) return _touch;
    return _light;
  }

  void start() {
    _sub?.cancel();
    // 高频采样（16ms）+ 较轻的平滑：光照跟进要快，慢了看着像卡顿
    _sub = accelerometerEventStream(
      samplingPeriod: const Duration(milliseconds: 16),
    ).listen(
      (e) {
        const g = 9.81;
        final x = (e.x / g).clamp(-1.0, 1.0);
        final y = (e.y / g).clamp(-1.0, 1.0);
        _light = Offset.lerp(_light, Offset(x, y), 0.45)!;
        if (!_sensorAlive) {
          _sensorAlive = true;
          _hasTouch = false;
        }
        notifyListeners();
      },
      onError: (Object e) {
        debugPrint('GoToDo: sensor stream error: $e');
        _sensorAlive = false;
      },
    );
  }

  /// 触摸降级：无传感器时由滚筒把触摸位置归一化后传进来
  void setTouch(Offset normalized) {
    if (_sensorAlive) return;
    _touch = Offset(
      normalized.dx.clamp(-1.0, 1.0),
      normalized.dy.clamp(-1.0, 1.0),
    );
    _hasTouch = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
