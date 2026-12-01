import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gotodo/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // mock path_provider：返回临时目录，隔离测试环境
    const pp = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pp, (call) async {
      return Directory.systemTemp.createTempSync('gotodo_test').path;
    });
    // mock 原生通道（备份等）：返回 null
    const native = MethodChannel('gotodo/native');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(native, (call) async => null);
  });

  testWidgets('App 启动冒烟测试', (WidgetTester tester) async {
    await tester.pumpWidget(const GoToDoApp());
    await tester.pump();
    // 文件 I/O 在测试环境(FakeAsync)不会完成，推进虚拟时钟触发 3 秒降级超时
    // （hasLocalFile 与 load 各有 3s 超时，串行执行）
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('新建清单'), findsOneWidget);
  });
}
