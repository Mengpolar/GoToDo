import 'dart:convert';
import 'dart:io';
import 'dart:math';

// hide Category：避免与 Flutter foundation 的同名注解类冲突
import 'package:flutter/foundation.dart' hide Category;
import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// 生成本地唯一 id（时间戳 + 随机后缀，无第三方依赖）
String newId() {
  final r = Random();
  final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final rnd =
      List.generate(6, (_) => r.nextInt(36)).map((v) => v.toRadixString(36)).join();
  return '$ts$rnd';
}

/// 全局数据仓库单例
final GoToDoRepository repo = GoToDoRepository();

/// 用户数据仓库：单 JSON 文件持久化 + ChangeNotifier 通知 UI 刷新
class GoToDoRepository extends ChangeNotifier {
  GoToDoRepository();

  GoToDoData _data = GoToDoData();
  File? _file;
  bool _loaded = false;

  bool get loaded => _loaded;
  GoToDoData get data => _data;

  // ---------- 载入 / 保存 ----------

  Future<File> _dataFile() async {
    final f = _file;
    if (f != null) return f;
    // 超时保护：文件系统异常时降级为内存模式，不阻塞启动
    final dir = await getApplicationDocumentsDirectory()
        .timeout(const Duration(seconds: 3));
    return _file = File('${dir.path}${Platform.pathSeparator}gotodo_data.json');
  }

  Future<void> load() async {
    try {
      final f = await _dataFile();
      // 文件 I/O 同样带超时：测试环境(FakeAsync)或文件系统卡死时降级为空数据
      if (await f.exists().timeout(const Duration(seconds: 3))) {
        final json =
            await f.readAsString().timeout(const Duration(seconds: 3));
        _data = GoToDoData.fromJson(jsonDecode(json) as Map<String, dynamic>);
      }
    } catch (e) {
      // 数据文件损坏时降级为空数据，避免崩溃；备份恢复可找回内容
      debugPrint('GoToDo: load data failed: $e');
      _data = GoToDoData();
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final f = await _dataFile();
    // 原子写：先写临时文件再重命名，避免写一半被截断
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(_data.toJson()));
    await tmp.rename(f.path);
  }

  /// 本地数据文件是否存在（判断是否全新安装）
  Future<bool> hasLocalFile() async {
    try {
      final f = await _dataFile();
      // 必须 await：未 await 的 Future 异常不会被本 try 捕获
      return await f.exists().timeout(const Duration(seconds: 3));
    } catch (_) {
      // 无法访问文件系统时按"非全新"处理，走常规载入流程
      return true;
    }
  }

  /// 供恢复备份使用：整体替换数据
  Future<void> replaceAll(GoToDoData d) async {
    _data = d;
    _loaded = true;
    await _save();
    notifyListeners();
  }

  // ---------- 清单卡片 ----------

  CheckList addList(String name, {String? categoryId}) {
    final l = CheckList(
        id: newId(), name: name.trim().isEmpty ? '新清单' : name.trim(), categoryId: categoryId);
    _data.lists.add(l);
    _saveThenNotify();
    return l;
  }

  void updateList(String id, {String? name, String? categoryId, String? coverPath}) {
    final l = _findList(id);
    if (l == null) return;
    if (name != null) l.name = name;
    if (categoryId != null) l.categoryId = categoryId;
    if (coverPath != null) l.coverPath = coverPath;
    _saveThenNotify();
  }

  void removeList(String id) {
    _data.lists.removeWhere((l) => l.id == id);
    _saveThenNotify();
  }

  /// 排序态：拖动调整顺序（存储顺序即展示顺序）
  void moveList(int from, int to) {
    if (from < 0 || from >= _data.lists.length) return;
    if (to < 0 || to >= _data.lists.length) return;
    if (from == to) return;
    final l = _data.lists.removeAt(from);
    _data.lists.insert(to, l);
    _saveThenNotify();
  }

  CheckList? listById(String id) => _findList(id);

  // ---------- 待办条目 ----------

  void addItem(String listId, String text) {
    final l = _findList(listId);
    if (l == null || text.trim().isEmpty) return;
    l.items.add(TodoItem(id: newId(), text: text.trim()));
    _saveThenNotify();
  }

  void toggleItem(String listId, String itemId) {
    final l = _findList(listId);
    final i = l?.items.where((e) => e.id == itemId).firstOrNull;
    if (i == null) return;
    i.done = !i.done;
    _saveThenNotify();
  }

  void removeItem(String listId, String itemId) {
    _findList(listId)?.items.removeWhere((e) => e.id == itemId);
    _saveThenNotify();
  }

  // ---------- 分类 ----------

  Category addCategory(String name) {
    final c = Category(id: newId(), name: name.trim().isEmpty ? '新分类' : name.trim());
    _data.categories.add(c);
    _saveThenNotify();
    return c;
  }

  void renameCategory(String id, String name) {
    final c = _data.categories.where((e) => e.id == id).firstOrNull;
    if (c == null || name.trim().isEmpty) return;
    c.name = name.trim();
    _saveThenNotify();
  }

  /// 删除分类：其下清单回到"未分类"
  void removeCategory(String id) {
    _data.categories.removeWhere((e) => e.id == id);
    for (final l in _data.lists) {
      if (l.categoryId == id) l.categoryId = null;
    }
    _saveThenNotify();
  }

  Category? categoryById(String id) =>
      _data.categories.where((e) => e.id == id).firstOrNull;

  String? categoryNameOf(String? categoryId) {
    if (categoryId == null) return null;
    return categoryById(categoryId)?.name;
  }

  // ---------- 备份时间 ----------

  void setLastBackupAt(DateTime t) {
    _data.lastBackupAt = t;
    _saveThenNotify();
  }

  // ---------- 内部 ----------

  CheckList? _findList(String id) =>
      _data.lists.where((l) => l.id == id).firstOrNull;

  void _saveThenNotify() {
    _save().then((_) {}, onError: (Object e) {
      debugPrint('GoToDo: save data failed: $e');
    });
    notifyListeners();
  }
}
