import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 应用更新服务：
/// - 通过 GitHub Releases 检查新版本（repo: Mengpolar/GoToDo）
/// - 下载 release 中的 APK 到应用缓存 cache/apk/（与 file_paths.xml 对应）
/// - 调用原生 installApk 拉起系统安装器（FileProvider 授权）
class UpdateService {
  static const _ch = MethodChannel('gotodo/native');
  static const _repo = 'Mengpolar/GoToDo';

  static final _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(minutes: 10),
    headers: {'Accept': 'application/vnd.github+json'},
  ));

  /// 当前应用版本号（如 0.0.2），来自 packageInfo
  static Future<String> currentVersion() async {
    final i = await PackageInfo.fromPlatform();
    return i.version;
  }

  /// 检查 GitHub Releases 上的最新版本。
  /// 返回 null = 已是最新或检查失败（网络异常等）。
  static Future<ReleaseInfo?> checkForUpdate(String currentVersion) async {
    try {
      final res = await _dio
          .get<Map<String, dynamic>>(
              'https://api.github.com/repos/$_repo/releases/latest')
          .timeout(const Duration(seconds: 15));
      final data = res.data;
      if (data == null) return null;
      final tag = data['tag_name'] as String?;
      if (tag == null) return null;
      final info = ReleaseInfo(
        version: tag.replaceFirst(RegExp(r'^v'), '').trim(),
        notes: (data['body'] as String?) ?? '',
        apkUrl: _firstApkUrl(data['assets'] as List<dynamic>?),
      );
      if (info.apkUrl == null) return null;
      return _isNewer(info.version, currentVersion) ? info : null;
    } catch (e) {
      return null;
    }
  }

  /// 取 release 资产中第一个 APK 的下载地址
  static String? _firstApkUrl(List<dynamic>? assets) {
    if (assets == null) return null;
    for (final a in assets) {
      final name = (a['name'] as String?)?.toLowerCase() ?? '';
      final url = a['browser_download_url'] as String?;
      if (name.endsWith('.apk') && url != null) return url;
    }
    return null;
  }

  /// 语义化版本比较：a 是否比 b 新（逐段数字比较，缺失段按 0）
  static bool _isNewer(String a, String b) {
    final av = a.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final bv = b.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final n = av.length > bv.length ? av.length : bv.length;
    for (var i = 0; i < n; i++) {
      final x = i < av.length ? av[i] : 0;
      final y = i < bv.length ? bv[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  /// 下载 APK 到 cache/apk/，完成后调用系统安装器。
  /// [onProgress] 参数为 0..1，未知总大小时为 -1。
  static Future<bool> downloadAndInstall(
    String url,
    void Function(double progress) onProgress,
  ) async {
    try {
      final tmp = await getTemporaryDirectory();
      final dir = Directory('${tmp.path}${Platform.pathSeparator}apk');
      if (!await dir.exists()) await dir.create(recursive: true);
      final savePath = '${dir.path}${Platform.pathSeparator}GoToDo-update.apk';

      await _dio.download(
        url,
        savePath,
        onReceiveProgress: (count, total) {
          onProgress(total > 0 ? count / total : -1);
        },
      );
      final ok = await _ch.invokeMethod<bool>('installApk', savePath);
      return ok == true;
    } catch (e) {
      return false;
    }
  }
}

/// GitHub Release 摘要
class ReleaseInfo {
  ReleaseInfo({
    required this.version,
    required this.notes,
    required this.apkUrl,
  });

  final String version;
  final String notes;
  final String? apkUrl;
}
