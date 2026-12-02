import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gotodo/state/light_controller.dart';
import 'package:gotodo/widgets/drum_carousel.dart';

/// 滚筒 3 卡滚动复现测试：
/// 用户反馈"只能在 1、2 之间切换，滚到第三张会瞬间弹回去"
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<int> pumpDrum(WidgetTester tester) async {
    int focus = -1;
    final light = LightController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DrumCarousel(
          count: 3,
          light: light,
          controller: DrumController(),
          dragFraction: ValueNotifier<double>(0),
          onFocusChanged: (i) => focus = i,
          onCardActivated: (_) {},
          itemBuilder: (c, i, f) => Center(child: Text('card$i')),
        ),
      ),
    ));
    await tester.pump();
    focus = 0;
    return Future.value(focus);
  }

  /// 慢速拖动：从 y0 拖到 y1，分 step 步，每步间隔 ms
  Future<void> slowDrag(WidgetTester tester, double y0, double y1,
      {int steps = 12, int ms = 16}) async {
    final g = await tester.startGesture(Offset(200, y0));
    final dy = (y1 - y0) / steps;
    var t = 0;
    for (int i = 0; i < steps; i++) {
      t += ms;
      await g.moveBy(Offset(0, dy), timeStamp: Duration(milliseconds: t));
      await tester.pump();
    }
    await g.up(timeStamp: Duration(milliseconds: t + ms));
    await tester.pump();
  }

  testWidgets('快速拖动：第1张 → 第3张', (tester) async {
    await pumpDrum(tester);
    // 手指上滑 280px ≈ 1.8 档，速度较快（动量封顶后仍应落到第 3 张）
    await slowDrag(tester, 400, 120);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final centerCard = _centerCardName(tester);
    debugPrint('DIAG fast drag 1->? center=$centerCard');
    expect(centerCard, 'card2', reason: '上滑约1.8档后应聚焦 card2（第三张）');
  });

  testWidgets('快速甩动：第1张 → 第3张', (tester) async {
    await pumpDrum(tester);
    final g = await tester.startGesture(const Offset(200, 400));
    var t = 0;
    for (int i = 0; i < 5; i++) {
      t += 16;
      await g.moveBy(const Offset(0, -50), timeStamp: Duration(milliseconds: t));
      await tester.pump();
    }
    await g.up(timeStamp: Duration(milliseconds: t));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final centerCard = _centerCardName(tester);
    debugPrint('DIAG fling 1->? center=$centerCard');
    expect(centerCard, 'card2', reason: '甩动后应聚焦 card2（第三张），不得绕圈弹回');
  });

  testWidgets('慢速拖动：第2张 → 第3张', (tester) async {
    await pumpDrum(tester);
    // 先滚到 card1（index1）
    await slowDrag(tester, 400, 240);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    debugPrint('DIAG after first drag center=${_centerCardName(tester)}');
    // 再滚一档到 card2
    await slowDrag(tester, 400, 240);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final centerCard = _centerCardName(tester);
    debugPrint('DIAG slow drag 2->? center=$centerCard');
    expect(centerCard, 'card2', reason: '两档慢速拖动后应聚焦 card2（第三张）');
  });

  testWidgets('滚过一整圈后可继续滚动（无限循环）', (tester) async {
    await pumpDrum(tester);
    // 连续 4 次单档拖动：0 → 1 → 2 → 3(≡0，已绕一圈) → 4(≡1)
    // 修复前：pos 被 spring 钳制在 ≤ n-1+1，第 4 次拖动永远回弹到 card0
    for (int i = 1; i <= 4; i++) {
      await slowDrag(tester, 400, 240);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final centerCard = _centerCardName(tester);
      debugPrint('DIAG loop drag#$i center=$centerCard');
      if (i == 3) {
        expect(centerCard, 'card0',
            reason: '第 3 次拖动应已绕回第 1 张（循环）');
      }
      if (i == 4) {
        expect(centerCard, 'card1',
            reason: '绕一圈后必须还能继续滚到下一张（无限循环）');
      }
    }
  });
}

/// 找出最接近屏幕垂直中心的卡片名（聚焦卡）
String _centerCardName(WidgetTester tester) {
  final size = tester.view.physicalSize /
      tester.view.devicePixelRatio;
  final centerY = size.height * 0.42; // centerFraction 默认 0.42
  debugPrint('DIAG window=(${size.width}x${size.height}) centerY=$centerY');
  String? best;
  double bestDist = double.infinity;
  for (final t in ['card0', 'card1', 'card2']) {
    final f = find.text(t);
    final rects = <String>[];
    for (final w in f.evaluate()) {
      final rect = tester.getRect(find.text(t).at(f.evaluate().toList().indexOf(w)));
      rects.add(rect.center.dy.toStringAsFixed(1));
      final d = (rect.center.dy - centerY).abs();
      if (d < bestDist) {
        bestDist = d;
        best = t;
      }
    }
    debugPrint('DIAG $t centers=$rects');
  }
  return best ?? 'none';
}
