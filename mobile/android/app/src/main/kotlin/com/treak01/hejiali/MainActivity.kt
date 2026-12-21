package com.treak01.hejiali

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private val capture get() = File(cacheDir, "capture/source.jpg")

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "hejiali/local").setMethodCallHandler { call, reply ->
            when (call.method) {
                "readSession", "writeSession", "clearSession" -> try {
                    val vault = SessionVault(noBackupFilesDir)
                    when (call.method) {
                        "readSession" -> reply.success(vault.read())
                        "writeSession" -> { vault.write(call.arguments as String); reply.success(null) }
                        else -> { vault.clear(); reply.success(null) }
                    }
                } catch (_: Exception) { reply.error("vault", "无法访问本机凭据", null) }
                "directory" -> reply.success(noBackupFilesDir.absolutePath)
                "camera", "gallery" -> {
                    if (pending != null) {
                        reply.error("busy", "已有选图操作", null)
                        return@setMethodCallHandler
                    }
                    pending = reply
                    try {
                        if (call.method == "camera") {
                            capture.parentFile!!.mkdirs()
                            capture.delete()
                            val uri = FileProvider.getUriForFile(this, "$packageName.capture", capture)
                            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
                                .putExtra(MediaStore.EXTRA_OUTPUT, uri)
                                .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivityForResult(intent, 502)
                        } else {
                            startActivityForResult(Intent(Intent.ACTION_GET_CONTENT).setType("image/*")
                                .addCategory(Intent.CATEGORY_OPENABLE), 501)
                        }
                    } catch (e: Exception) {
                        pending = null
                        reply.error("picker", "无法打开相机或相册", null)
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    @Deprecated("Android activity result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 501 && requestCode != 502) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val reply = pending ?: return
        val source = if (requestCode == 502) Uri.fromFile(capture) else data?.data
        if (resultCode != Activity.RESULT_OK || source == null) {
            pending = null
            capture.delete()
            reply.success(null)
            return
        }
        Thread {
            val bytes = runCatching { jpeg(source) }.getOrNull()
            capture.delete()
            runOnUiThread {
                pending = null
                if (bytes == null) reply.error("image", "无法读取图片", null) else reply.success(bytes)
            }
        }.start()
    }

    private fun jpeg(uri: Uri): ByteArray {
        fun stream() = requireNotNull(contentResolver.openInputStream(uri))
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        stream().use { BitmapFactory.decodeStream(it, null, opts) }
        opts.inJustDecodeBounds = false
        while (maxOf(opts.outWidth, opts.outHeight) / opts.inSampleSize > 1920) opts.inSampleSize *= 2
        val bitmap = requireNotNull(stream().use { BitmapFactory.decodeStream(it, null, opts) })
        val orientation = runCatching {
            stream().use { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1) }
        }.getOrDefault(1)
        val matrix = Matrix()
        if (orientation in listOf(2, 4, 5, 7)) matrix.postScale(-1f, 1f)
        matrix.postRotate(when (orientation) { 3, 4 -> 180f; 6, 7 -> 90f; 5, 8 -> 270f; else -> 0f })
        val image = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        return ByteArrayOutputStream().use {
            check(image.compress(Bitmap.CompressFormat.JPEG, 85, it))
            it.toByteArray()
        }
    }
}
