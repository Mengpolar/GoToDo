package com.mengpolar.gotodo

import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    private val backupDir = "${Environment.DIRECTORY_DOWNLOADS}/GoToDo"
    private val backupName = "GoToDo-backup.json"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gotodo/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "exportBackup" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("BAD_ARGS", "bytes required", null)
                        } else {
                            try {
                                result.success(exportBackup(bytes))
                            } catch (e: Exception) {
                                result.error("EXPORT_FAIL", e.message, null)
                            }
                        }
                    }
                    "readBackup" -> {
                        try {
                            result.success(readBackup())
                        } catch (e: Exception) {
                            result.error("READ_FAIL", e.message, null)
                        }
                    }
                    "installApk" -> {
                        val path = call.arguments as? String
                        result.success(path != null && installApk(path))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * 导出备份到公共下载目录 Download/GoToDo/（MediaStore 写入，无需存储权限）。
     * 每次导出前删除旧备份，只保留最新一份。
     */
    private fun exportBackup(bytes: ByteArray): String {
        val resolver = contentResolver
        val uri = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val proj = arrayOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.RELATIVE_PATH,
        )
        resolver.query(
            uri,
            proj,
            "${MediaStore.MediaColumns.RELATIVE_PATH}=?",
            arrayOf(backupDir),
            null,
        )?.use { c ->
            while (c.moveToNext()) {
                try {
                    resolver.delete(ContentUris.withAppendedId(uri, c.getLong(0)), null, null)
                } catch (_: Exception) {
                    // 旧备份删除失败不阻塞新备份写入
                }
            }
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, backupName)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
            put(MediaStore.MediaColumns.RELATIVE_PATH, backupDir)
        }
        val item = resolver.insert(uri, values)
            ?: throw IllegalStateException("MediaStore insert failed")
        resolver.openOutputStream(item)?.use { it.write(bytes) }
            ?: throw IllegalStateException("openOutputStream failed")
        return "$backupDir/$backupName"
    }

    /** 读取最新备份文件内容；不存在时返回 null（用于卸载重装后检测恢复） */
    private fun readBackup(): ByteArray? {
        val resolver = contentResolver
        val uri = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val proj = arrayOf(MediaStore.MediaColumns._ID)
        resolver.query(
            uri,
            proj,
            "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND ${MediaStore.MediaColumns.DISPLAY_NAME}=?",
            arrayOf(backupDir, backupName),
            "${MediaStore.MediaColumns._ID} DESC",
            null,
        )?.use { c ->
            if (c.moveToFirst()) {
                val fileUri = ContentUris.withAppendedId(uri, c.getLong(0))
                resolver.openInputStream(fileUri)?.use { input ->
                    return input.readBytes()
                }
            }
        }
        return null
    }

    /** 请求系统安装 APK（文件位于 cache/apk/，经 FileProvider 授权读取） */
    private fun installApk(path: String): Boolean {
        val f = File(path)
        if (!f.exists()) return false
        return try {
            val uri: Uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
            } else {
                Uri.fromFile(f)
            }
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            startActivity(intent)
            true
        } catch (e: Exception) {
            Toast.makeText(this, "无法启动安装器：${e.message}", Toast.LENGTH_SHORT).show()
            false
        }
    }
}
