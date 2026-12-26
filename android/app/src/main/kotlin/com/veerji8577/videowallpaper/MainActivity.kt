package com.veerji8577.videowallpaper

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "video_wallpaper/storage"
    private val permissionRequestCode = 731
    private var pendingSourcePath: String? = null
    private var pendingFileName: String? = null
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method != "saveVideo") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val sourcePath = call.argument<String>("sourcePath")
                val fileName = call.argument<String>("fileName")
                if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENT", "Video source and filename are required.", null)
                    return@setMethodCallHandler
                }
                saveVideo(sourcePath, fileName, result)
            }
    }

    private fun saveVideo(sourcePath: String, fileName: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            pendingSourcePath = sourcePath
            pendingFileName = fileName
            pendingResult = result
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                permissionRequestCode
            )
            return
        }

        try {
            val source = File(sourcePath)
            if (!source.isFile) {
                result.error("SOURCE_NOT_FOUND", "Downloaded video file was not found.", null)
                return
            }
            val safeName = fileName.replace(Regex("[^A-Za-z0-9._-]"), "_").take(100)
            val savedPath = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                saveToMediaStore(source, safeName)
            } else {
                saveToLegacyDownloads(source, safeName)
            }
            MediaScannerConnection.scanFile(this, arrayOf(savedPath), arrayOf("video/mp4"), null)
            result.success(savedPath)
        } catch (error: Exception) {
            result.error("SAVE_FAILED", error.message ?: "Could not save video.", null)
        }
    }

    private fun saveToMediaStore(source: File, fileName: String): String {
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
            put(MediaStore.MediaColumns.MIME_TYPE, "video/mp4")
            put(
                MediaStore.MediaColumns.RELATIVE_PATH,
                "${Environment.DIRECTORY_DOWNLOADS}/VideoWallpaper"
            )
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: error("Could not create a MediaStore entry.")
        try {
            contentResolver.openOutputStream(uri)?.use { output ->
                source.inputStream().use { input -> input.copyTo(output) }
            } ?: error("Could not open the saved video.")
            contentResolver.update(uri, ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
            }, null, null)
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
        return File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "VideoWallpaper/$fileName"
        ).absolutePath
    }

    private fun saveToLegacyDownloads(source: File, fileName: String): String {
        val directory = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "VideoWallpaper"
        )
        if (!directory.exists() && !directory.mkdirs()) {
            error("Could not create the Downloads/VideoWallpaper folder.")
        }
        val destination = File(directory, fileName)
        source.copyTo(destination, overwrite = true)
        return destination.absolutePath
    }

    @Deprecated("Deprecated in Android")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != permissionRequestCode) return

        val result = pendingResult
        val sourcePath = pendingSourcePath
        val fileName = pendingFileName
        pendingResult = null
        pendingSourcePath = null
        pendingFileName = null

        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED &&
            result != null && sourcePath != null && fileName != null
        ) {
            saveVideo(sourcePath, fileName, result)
        } else {
            result?.error("PERMISSION_DENIED", "Storage permission is required to save this video.", null)
        }
    }
}
