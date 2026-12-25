package app.myhzcu.my_hzcu

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

class ImagePickerBridge(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "app.myhzcu.my_hzcu/image_picker"
        private const val REQ_GALLERY = 4021
        private const val REQ_CAMERA = 4022
        private const val MAX_DIMENSION = 1920
    }

    private var pendingResult: MethodChannel.Result? = null
    private var pendingCameraFile: File? = null

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "pickImage") {
            result.notImplemented()
            return
        }
        val source = call.argument<String>("source") ?: "gallery"
        pendingResult?.success(null)
        pendingResult = result
        if (source == "camera") {
            launchCamera()
        } else {
            launchGallery()
        }
    }

    private fun launchGallery() {
        try {
            val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                type = "image/*"
                addCategory(Intent.CATEGORY_OPENABLE)
            }
            activity.startActivityForResult(intent, REQ_GALLERY)
        } catch (e: Exception) {
            finishWithError("PICK_ERROR", e.message ?: "无法打开相册")
        }
    }

    private fun launchCamera() {
        try {
            val file = File(activity.cacheDir, "leave_voucher_${System.currentTimeMillis()}.jpg")
            pendingCameraFile = file
            val uri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                file,
            )
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivityForResult(intent, REQ_CAMERA)
        } catch (e: Exception) {
            pendingCameraFile = null
            finishWithError("CAMERA_ERROR", e.message ?: "无法打开相机")
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_GALLERY && requestCode != REQ_CAMERA) {
            return false
        }
        val result = pendingResult
        pendingResult = null
        val cameraFile = pendingCameraFile
        pendingCameraFile = null

        if (result == null) {
            return true
        }
        if (resultCode != Activity.RESULT_OK) {
            cameraFile?.delete()
            result.success(null)
            return true
        }

        try {
            val jpegBytes = when (requestCode) {
                REQ_GALLERY -> {
                    val uri = data?.data
                    if (uri == null) {
                        result.success(null)
                        return true
                    }
                    decodeAndCompressUri(uri)
                }
                REQ_CAMERA -> {
                    if (cameraFile != null && cameraFile.exists() && cameraFile.length() > 0) {
                        val bytes = decodeAndCompressFile(cameraFile)
                        cameraFile.delete()
                        bytes
                    } else {
                        @Suppress("DEPRECATION")
                        val thumb = data?.extras?.get("data") as? Bitmap
                        if (thumb != null) compressBitmap(thumb) else null
                    }
                }
                else -> null
            }

            if (jpegBytes == null || jpegBytes.isEmpty()) {
                result.error("DECODE_ERROR", "无法读取所选图片", null)
                return true
            }
            result.success(
                mapOf(
                    "filename" to "voucher.jpg",
                    "bytes" to jpegBytes,
                    "mimeType" to "image/jpeg",
                ),
            )
        } catch (e: Exception) {
            result.error("IMAGE_ERROR", e.message ?: "图片处理失败", null)
        }
        return true
    }

    private fun decodeAndCompressUri(uri: Uri): ByteArray? {
        val raw = activity.contentResolver.openInputStream(uri)?.use { it.readBytes() }
            ?: return null
        val bitmap = BitmapFactory.decodeByteArray(raw, 0, raw.size) ?: return null
        return compressBitmap(bitmap)
    }

    private fun decodeAndCompressFile(file: File): ByteArray? {
        val bitmap = BitmapFactory.decodeFile(file.absolutePath) ?: return null
        return compressBitmap(bitmap)
    }

    private fun compressBitmap(source: Bitmap): ByteArray {
        val longest = max(source.width, source.height)
        val scaled = if (longest > MAX_DIMENSION) {
            val ratio = MAX_DIMENSION.toFloat() / longest.toFloat()
            val w = (source.width * ratio).roundToInt().coerceAtLeast(1)
            val h = (source.height * ratio).roundToInt().coerceAtLeast(1)
            Bitmap.createScaledBitmap(source, w, h, true)
        } else {
            source
        }
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, 80, out)
        if (scaled !== source) {
            scaled.recycle()
        }
        source.recycle()
        return out.toByteArray()
    }

    private fun finishWithError(code: String, message: String) {
        val pending = pendingResult
        pendingResult = null
        pending?.error(code, message, null)
    }
}
