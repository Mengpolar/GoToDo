import 'package:flutter_test/flutter_test.dart';

import 'package:gotodo/main.dart';

void main() {
  testWidgets('App 启动冒烟测试', (WidgetTester tester) async {
    await tester.pumpWidget(const GoToDoApp());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('GoToDo'), findsOneWidget);
  });
}
