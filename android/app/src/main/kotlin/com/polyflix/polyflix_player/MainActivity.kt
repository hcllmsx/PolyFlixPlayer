package com.polyflix.polyflix_player

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.database.ContentObserver
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.polyflix.player/storage_permission"
    private val REQUEST_CODE_PICK_VIDEOS = 2002
    private var pendingPickResult: MethodChannel.Result? = null
    private var volumeObserver: ContentObserver? = null
    private var mediaChannel: MethodChannel? = null
    private var lastReportedVolume: Double = -1.0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasStoragePermission" -> {
                    val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        Environment.isExternalStorageManager()
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
                    } else {
                        true
                    }
                    result.success(granted)
                }
                "requestStoragePermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        try {
                            val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {
                                data = Uri.parse("package:$packageName")
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            val intent = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                            startActivity(intent)
                            result.success(true)
                        }
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        requestPermissions(
                            arrayOf(
                                Manifest.permission.READ_EXTERNAL_STORAGE,
                                Manifest.permission.WRITE_EXTERNAL_STORAGE
                            ),
                            1001
                        )
                        result.success(true)
                    } else {
                        result.success(true)
                    }
                }
                "pickVideoFiles" -> {
                    if (pendingPickResult != null) {
                        pendingPickResult?.error("ALREADY_ACTIVE", "Another pick operation is in progress", null)
                        pendingPickResult = null
                    }
                    pendingPickResult = result
                    try {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("video/*", "audio/*", "application/octet-stream", "*/*"))
                        }
                        startActivityForResult(intent, REQUEST_CODE_PICK_VIDEOS)
                    } catch (e: Exception) {
                        try {
                            val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                            }
                            startActivityForResult(intent, REQUEST_CODE_PICK_VIDEOS)
                        } catch (ex: Exception) {
                            pendingPickResult?.error("LAUNCH_FAILED", ex.message, null)
                            pendingPickResult = null
                        }
                    }
                }
                "getAppDataDirPath" -> {
                    val dataDir = File(filesDir, "PolyFlixPlayer")
                    if (!dataDir.exists()) dataDir.mkdirs()
                    result.success(dataDir.absolutePath)
                }
                "getCacheSize" -> {
                    val totalBytes = calculateCacheSize(this)
                    result.success(totalBytes)
                }
                "clearCache" -> {
                    val clearedBytes = clearAppCache(this)
                    result.success(clearedBytes)
                }
                "getModelsDirPath" -> {
                    val modelsDir = File(filesDir, "models/whisper")
                    if (!modelsDir.exists()) modelsDir.mkdirs()
                    result.success(modelsDir.absolutePath)
                }
                "getModelsSize" -> {
                    val modelsDir = File(filesDir, "models")
                    result.success(getFolderSize(modelsDir))
                }
                "clearModels" -> {
                    val modelsDir = File(filesDir, "models")
                    val before = getFolderSize(modelsDir)
                    modelsDir.deleteRecursivelySafe()
                    result.success(before)
                }
                "getBundledEngineInfo" -> {
                    // Android 端 llama.cpp 翻译引擎（libllama_server.so 等）随 APK 的
                    // jniLibs 分发，安装时解压到 nativeLibraryDir；Android 10+ 只允许
                    // 执行该目录下的文件，所以这里把路径和系统版本一起交给 Dart。
                    result.success(
                        mapOf(
                            "nativeLibraryDir" to (applicationInfo.nativeLibraryDir ?: ""),
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "supportedAbis" to Build.SUPPORTED_ABIS.toList()
                        )
                    )
                }
                "getDeviceCapabilities" -> {
                    val runtime = Runtime.getRuntime()
                    val totalMemMB = runtime.maxMemory() / (1024 * 1024)
                    val cpuCores = runtime.availableProcessors()
                    // 获取系统总物理内存（更准确）
                    val activityManager = getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                    val memInfo = android.app.ActivityManager.MemoryInfo()
                    activityManager.getMemoryInfo(memInfo)
                    val systemRamMB = memInfo.totalMem / (1024 * 1024)
                    result.success(mapOf(
                        "cpuCores" to cpuCores,
                        "systemRamMB" to systemRamMB,
                        "jvmMaxMemMB" to totalMemMB
                    ))
                }
                else -> result.notImplemented()
            }
        }

        volumeControlStream = AudioManager.STREAM_MUSIC

        val media = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.polyflix.player/media_control")
        mediaChannel = media
        media.setMethodCallHandler { call, result ->
            when (call.method) {
                "getBrightness" -> {
                    try {
                        val lp = window.attributes
                        if (lp.screenBrightness >= 0f) {
                            result.success(lp.screenBrightness.toDouble())
                        } else {
                            val sysVal = Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128)
                            result.success((sysVal / 255.0).coerceIn(0.01, 1.0))
                        }
                    } catch (_: Exception) {
                        result.success(0.5)
                    }
                }
                "setBrightness" -> {
                    val value = call.argument<Double>("brightness") ?: 0.5
                    val lp = window.attributes
                    lp.screenBrightness = value.toFloat().coerceIn(0.01f, 1.0f)
                    window.attributes = lp
                    result.success(true)
                }
                "resetBrightness" -> {
                    val lp = window.attributes
                    lp.screenBrightness = android.view.WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                    window.attributes = lp
                    result.success(true)
                }
                "getVolume" -> {
                    try {
                        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                        if (am != null) {
                            val current = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                            val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                            val percent = if (max > 0) current.toDouble() / max else 0.5
                            result.success(percent)
                        } else {
                            result.success(0.5)
                        }
                    } catch (_: Exception) {
                        result.success(0.5)
                    }
                }
                "setVolume" -> {
                    try {
                        val volume = call.argument<Double>("volume") ?: 0.5
                        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                        if (am != null) {
                            val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                            val target = Math.round(volume * max).toInt().coerceIn(0, max)
                            lastReportedVolume = if (max > 0) target.toDouble() / max else 0.0
                            am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
        setupVolumeObserver()
    }

    private fun setupVolumeObserver() {
        if (volumeObserver != null) return
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                super.onChange(selfChange)
                try {
                    val current = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                    val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    val percent = if (max > 0) current.toDouble() / max else 0.5
                    if (Math.abs(percent - lastReportedVolume) > 0.001) {
                        lastReportedVolume = percent
                        mediaChannel?.invokeMethod("onVolumeChanged", percent)
                    }
                } catch (_: Exception) {}
            }
        }
        try {
            contentResolver.registerContentObserver(
                Settings.System.CONTENT_URI,
                true,
                observer
            )
            volumeObserver = observer
        } catch (_: Exception) {}
    }

    override fun onDestroy() {
        super.onDestroy()
        volumeObserver?.let {
            try {
                contentResolver.unregisterContentObserver(it)
            } catch (_: Exception) {}
            volumeObserver = null
        }
    }


    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_CODE_PICK_VIDEOS) {
            val res = pendingPickResult ?: return
            pendingPickResult = null

            if (resultCode != Activity.RESULT_OK || data == null) {
                res.success(emptyList<Map<String, String>>())
                return
            }

            val uris = mutableListOf<Uri>()
            data.clipData?.let { clipData ->
                for (i in 0 until clipData.itemCount) {
                    uris.add(clipData.getItemAt(i).uri)
                }
            } ?: data.data?.let { uri ->
                uris.add(uri)
            }

            val results = mutableListOf<Map<String, String>>()
            for (uri in uris) {
                val realPath = UriUtils.getPath(this, uri)
                val fileName = UriUtils.getFileName(this, uri, realPath)
                if (realPath != null && UriUtils.isReadableFile(realPath)) {
                    results.add(mapOf("path" to realPath, "name" to fileName))
                } else {
                    // 真实路径无法解析或无权直读（如 Android 13+ FUSE 拦截未授权音频）时，
                    // 利用 SAF 临时授权拷入应用私有缓存目录兜底
                    val copyPath = UriUtils.copyToCacheIfNeeded(this, uri, fileName)
                    if (copyPath != null) {
                        results.add(mapOf("path" to copyPath, "name" to fileName))
                    }
                }
            }
            res.success(results)
        }
    }

    private fun calculateCacheSize(context: Context): Long {
        var size: Long = 0
        context.cacheDir?.let { size += getFolderSize(it) }
        context.codeCacheDir?.let { size += getFolderSize(it) }
        context.externalCacheDirs?.forEach { dir ->
            if (dir != null) size += getFolderSize(dir)
        }
        return size
    }

    private fun getFolderSize(file: File): Long {
        var size: Long = 0
        try {
            if (file.isDirectory) {
                file.listFiles()?.forEach { child ->
                    size += getFolderSize(child)
                }
            } else {
                size += file.length()
            }
        } catch (_: Exception) {}
        return size
    }

    private fun clearAppCache(context: Context): Long {
        val before = calculateCacheSize(context)
        context.cacheDir?.cleanDirectoryContents()
        context.codeCacheDir?.cleanDirectoryContents()
        context.externalCacheDirs?.forEach { dir ->
            dir?.cleanDirectoryContents()
        }
        val after = calculateCacheSize(context)
        return maxOf(0L, before - after)
    }

    private fun File.cleanDirectoryContents() {
        try {
            if (isDirectory) {
                listFiles()?.forEach { it.deleteRecursivelySafe() }
            }
        } catch (_: Exception) {}
    }

    private fun File.deleteRecursivelySafe() {
        try {
            if (isDirectory) {
                listFiles()?.forEach { it.deleteRecursivelySafe() }
            }
            delete()
        } catch (_: Exception) {}
    }
}

object UriUtils {
    fun getPath(context: Context, uri: Uri): String? {
        if (uri.scheme.equals("file", ignoreCase = true)) {
            return uri.path
        }

        if (DocumentsContract.isDocumentUri(context, uri)) {
            val docId = DocumentsContract.getDocumentId(uri)

            // ExternalStorageProvider
            if (isExternalStorageDocument(uri)) {
                val split = docId.split(":")
                val type = split[0]
                if ("primary".equals(type, ignoreCase = true)) {
                    val rel = if (split.size > 1) split[1] else ""
                    return "${Environment.getExternalStorageDirectory()}/$rel"
                } else {
                    val rel = if (split.size > 1) split[1] else ""
                    val path = "/storage/$type/$rel"
                    if (File(path).exists()) return path
                    return "/storage/emulated/0/$rel"
                }
            }

            // DownloadsProvider
            if (isDownloadsDocument(uri)) {
                if (docId.startsWith("raw:")) {
                    return docId.removePrefix("raw:")
                }
                try {
                    val contentUri = ContentUris.withAppendedId(
                        Uri.parse("content://downloads/public_downloads"),
                        docId.toLong()
                    )
                    getDataColumn(context, contentUri, null, null)?.let { return it }
                } catch (_: Exception) {}
            }

            // MediaProvider
            if (isMediaDocument(uri)) {
                val split = docId.split(":")
                val type = split[0]
                val contentUri: Uri = when (type) {
                    "image" -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    "video" -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                    "audio" -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                    else -> MediaStore.Files.getContentUri("external")
                }
                val selection = "_id=?"
                val selectionArgs = arrayOf(if (split.size > 1) split[1] else docId)
                return getDataColumn(context, contentUri, selection, selectionArgs)
            }
        }

        // MediaStore (and general)
        if ("content".equals(uri.scheme, ignoreCase = true)) {
            if (isGooglePhotosUri(uri)) return uri.lastPathSegment
            return getDataColumn(context, uri, null, null)
        }

        return null
    }

    private fun getDataColumn(
        context: Context,
        uri: Uri,
        selection: String?,
        selectionArgs: Array<String>?
    ): String? {
        var cursor: Cursor? = null
        val column = MediaStore.MediaColumns.DATA
        val projection = arrayOf(column)
        try {
            cursor = context.contentResolver.query(uri, projection, selection, selectionArgs, null)
            if (cursor != null && cursor.moveToFirst()) {
                val columnIndex = cursor.getColumnIndexOrThrow(column)
                return cursor.getString(columnIndex)
            }
        } catch (_: Exception) {
        } finally {
            cursor?.close()
        }
        return null
    }

    fun getFileName(context: Context, uri: Uri, fallbackPath: String?): String {
        if (fallbackPath != null) {
            val name = File(fallbackPath).name
            if (name.isNotEmpty()) return name
        }
        var name = "video_${System.currentTimeMillis()}.mp4"
        try {
            context.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx >= 0) {
                        val n = cursor.getString(nameIdx)
                        if (!n.isNullOrEmpty()) name = n
                    }
                }
            }
        } catch (_: Exception) {}
        return name
    }

    fun isReadableFile(path: String): Boolean {
        return try {
            val file = File(path)
            if (!file.exists() || !file.isFile || !file.canRead()) return false
            // Android 11+ FUSE 下 exists()/canRead() 仍可能放行，必须实际打开校验可读性
            file.inputStream().use { it.read() }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun copyToCacheIfNeeded(context: Context, uri: Uri, fileName: String): String? {
        return try {
            val uriHash = uri.toString().hashCode().toUInt().toString(16).padStart(8, '0')
            val safeName = File(fileName).name.ifEmpty { "media_${System.currentTimeMillis()}" }
            val cacheFolder = File(File(context.cacheDir, "picked_media"), uriHash)
            if (!cacheFolder.exists()) cacheFolder.mkdirs()
            val targetFile = File(cacheFolder, safeName)
            val input = context.contentResolver.openInputStream(uri) ?: return null
            input.use { stream ->
                targetFile.outputStream().use { output ->
                    stream.copyTo(output)
                }
            }
            targetFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun isExternalStorageDocument(uri: Uri) =
        "com.android.externalstorage.documents" == uri.authority

    private fun isDownloadsDocument(uri: Uri) =
        "com.android.providers.downloads.documents" == uri.authority

    private fun isMediaDocument(uri: Uri) =
        "com.android.providers.media.documents" == uri.authority

    private fun isGooglePhotosUri(uri: Uri) =
        "com.google.android.apps.photos.content" == uri.authority
}
