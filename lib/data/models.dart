/// GoToDo 数据模型。
/// 全部用户数据持久化在单个 JSON 文件中（见 repository.dart），
/// 该 JSON 同时作为备份导出/恢复的最小单位。
library;

/// 待办条目：文本 + 勾选
class TodoItem {
  TodoItem({required this.id, required this.text, this.done = false});

  final String id;
  String text;
  bool done;

  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'done': done};

  factory TodoItem.fromJson(Map<String, dynamic> json) => TodoItem(
        id: json['id'] as String,
        text: json['text'] as String,
        done: (json['done'] as bool?) ?? false,
      );
}

/// 分类：用户自定义，用于首页卡片筛选
class Category {
  Category({required this.id, required this.name});

  final String id;
  String name;

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  factory Category.fromJson(Map<String, dynamic> json) => Category(
        id: json['id'] as String,
        name: json['name'] as String,
      );
}

/// 清单卡片：首页滚筒中的一张卡片，点击进入后是它自己的待办清单
class CheckList {
  CheckList({
    required this.id,
    required this.name,
    this.categoryId,
    this.coverPath,
    List<TodoItem>? items,
    DateTime? createdAt,
  })  : items = items ?? [],
        createdAt = createdAt ?? DateTime.now();

  final String id;
  String name;

  /// 所属分类 id，null = 未分类
  String? categoryId;

  /// 卡片背景图（本地已裁剪文件路径），null = 默认纯黑
  String? coverPath;

  List<TodoItem> items;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'categoryId': categoryId,
        'coverPath': coverPath,
        'items': items.map((e) => e.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
      };

  factory CheckList.fromJson(Map<String, dynamic> json) => CheckList(
        id: json['id'] as String,
        name: json['name'] as String,
        categoryId: json['categoryId'] as String?,
        coverPath: json['coverPath'] as String?,
        items: (json['items'] as List<dynamic>?)
                ?.map((e) => TodoItem.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        createdAt:
            DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      );
}

/// 全部用户数据
class GoToDoData {
  GoToDoData({
    List<Category>? categories,
    List<CheckList>? lists,
    this.lastBackupAt,
  })  : categories = categories ?? [],
        lists = lists ?? [];

  /// 数据结构版本，后续升级格式时用于迁移
  final int schema = 1;

  List<Category> categories;
  List<CheckList> lists;

  /// 最近一次备份导出时间
  DateTime? lastBackupAt;

  Map<String, dynamic> toJson() => {
        'schema': schema,
        'categories': categories.map((e) => e.toJson()).toList(),
        'lists': lists.map((e) => e.toJson()).toList(),
        'lastBackupAt': lastBackupAt?.toIso8601String(),
      };

  factory GoToDoData.fromJson(Map<String, dynamic> json) => GoToDoData(
        categories: (json['categories'] as List<dynamic>?)
                ?.map((e) => Category.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        lists: (json['lists'] as List<dynamic>?)
                ?.map((e) => CheckList.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
        lastBackupAt: DateTime.tryParse(json['lastBackupAt'] as String? ?? ''),
      );
}
