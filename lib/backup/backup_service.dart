import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/repository.dart';

/// 备份服务：
/// - 导出：整个数据 JSON 写入公共下载目录 Download/GoToDo/（MediaStore，免权限）
/// - 只保留最新一份：原生层每次导出前删除旧文件
/// - 每天首次打开自动导出；卸载重装后检测到备份可恢复
class BackupService {
  static const _ch = MethodChannel('gotodo/native');

  /// Download/GoToDo/ 下是否存在备份文件
  static Future<bool> hasBackup() async {
    try {
      return await _ch.invokeMethod<bool>('readBackup') != null;
    } catch (_) {
      return false;
    }
  }

  static Future<Uint8List?> readBackup() async {
    try {
      return await _ch.invokeMethod<Uint8List>('readBackup');
    } catch (_) {
      return null;
    }
  }

  /// 立即导出当前数据；成功则更新 lastBackupAt
  static Future<bool> exportNow(GoToDoRepository repo) async {
    try {
      final json = jsonEncode(repo.data.toJson());
      final path = await _ch.invokeMethod<String>(
        'exportBackup',
        {'bytes': Uint8List.fromList(utf8.encode(json))},
      );
      repo.setLastBackupAt(DateTime.now());
      debugPrint('GoToDo: backup exported to $path');
      return path != null;
    } catch (e) {
      debugPrint('GoToDo: backup export failed: $e');
      return false;
    }
  }

  /// 每天首次打开时自动备份（以本地时区日期判断）
  static Future<void> maybeDailyBackup(GoToDoRepository repo) async {
    final last = repo.data.lastBackupAt;
    final now = DateTime.now();
    final sameDay = last != null &&
        last.year == now.year &&
        last.month == now.month &&
        last.day == now.day;
    if (!sameDay) {
      await exportNow(repo);
    }
  }

  /// 从备份字节恢复数据（整体替换）
  static Future<bool> restoreFromBytes(
    Uint8List bytes,
    GoToDoRepository repo,
  ) async {
    try {
      final data =
          GoToDoData.fromJson(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
      await repo.replaceAll(data);
      return true;
    } catch (e) {
      debugPrint('GoToDo: backup restore failed: $e');
      return false;
    }
  }
}
