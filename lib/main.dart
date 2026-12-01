import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'pages/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 强制竖屏（App 核心交互为竖屏滚筒）
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const GoToDoApp());
}

class GoToDoApp extends StatelessWidget {
  const GoToDoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GoToDo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.white,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}
