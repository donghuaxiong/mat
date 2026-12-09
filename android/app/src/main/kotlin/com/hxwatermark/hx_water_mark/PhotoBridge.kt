package com.hxwatermark.hx_water_mark

import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import androidx.heifwriter.HeifWriter
import android.net.Uri
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.documentfile.provider.DocumentFile
import androidx.exifinterface.media.ExifInterface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.DataInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Android side of `com.hxwatermark/photos`.
 *
 * Every path handed to Dart is either a real cache file or a `content://` URI.
 * The bridge resolves both, so the Dart layer never touches storage itself.
 */
class PhotoBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val photos = MethodChannel(messenger, "com.hxwatermark/photos")
    private val commands = MethodChannel(messenger, "com.hxwatermark/commands")
    private val worker = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())

    private var pending: Pair<Int, MethodChannel.Result>? = null
    private val pendingOpenFiles = ArrayList<String>()
    private var openFilesReady = false

    private val prefs by lazy {
        activity.getSharedPreferences("mat-workspace", Activity.MODE_PRIVATE)
    }

    companion object {
        const val REQ_PHOTOS = 4101
        const val REQ_DIRECTORY = 4102
        const val REQ_LOGO = 4103
        const val REQ_PRESETS = 4104
        const val DEFAULT_EXPORT_DIRECTORY = "Pictures/Mat"
        private val PHOTO_EXTENSIONS = setOf("jpeg", "jpg", "jpe", "jfif", "png", "heic", "heif")
        private val RATIONAL_TAGS = listOf(
            ExifInterface.TAG_FOCAL_LENGTH,
            ExifInterface.TAG_F_NUMBER,
            ExifInterface.TAG_EXPOSURE_TIME,
            ExifInterface.TAG_EXPOSURE_BIAS_VALUE,
        )
        private val PRESERVED_TAGS = listOf(
            ExifInterface.TAG_MAKE,
            ExifInterface.TAG_MODEL,
            ExifInterface.TAG_LENS_MODEL,
            ExifInterface.TAG_FOCAL_LENGTH,
            ExifInterface.TAG_F_NUMBER,
            ExifInterface.TAG_EXPOSURE_TIME,
            ExifInterface.TAG_ISO_SPEED_RATINGS,
            ExifInterface.TAG_DATETIME_ORIGINAL,
        )
    }

    fun attach() {
        photos.setMethodCallHandler { call, result -> handle(call, result) }
        commands.setMethodCallHandler { call, result ->
            when (call.method) {
                "takePendingOpenFiles" -> {
                    openFilesReady = true
                    val paths = ArrayList(pendingOpenFiles)
                    pendingOpenFiles.clear()
                    result.success(paths)
                }
                "releaseFinderOpenFiles" -> result.success(null)
                else -> result.notImplemented()
            }
        }
    }

    /** Queue URIs delivered by ACTION_SEND / ACTION_VIEW before Dart is ready. */
    fun acceptShared(intent: Intent?) {
        val incoming = ArrayList<String>()
        when (intent?.action) {
            Intent.ACTION_SEND -> {
                val uri = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                if (uri != null) incoming.add(uri.toString())
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val uris = intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                uris?.forEach { incoming.add(it.toString()) }
            }
            Intent.ACTION_VIEW -> {
                val uri = intent.data
                if (uri != null) incoming.add(uri.toString())
            }
        }
        if (incoming.isEmpty()) return
        val accepted = incoming.filter { isPhotoUri(it) }
        if (accepted.isEmpty()) return
        pendingOpenFiles.addAll(accepted)
        if (openFilesReady) {
            commands.invokeMethod("openFilesAvailable", null)
        }
    }

    private fun isPhotoUri(value: String): Boolean {
        val name = displayName(Uri.parse(value)) ?: return false
        return PHOTO_EXTENSIONS.contains(name.substringAfterLast('.', "").lowercase(Locale.US))
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
        when (call.method) {
            "choosePhotos" -> choose(REQ_PHOTOS, result)
            "chooseDirectory" -> choose(REQ_DIRECTORY, result)
            "chooseLogo" -> choose(REQ_LOGO, result)
            "choosePresetFiles" -> choose(REQ_PRESETS, result)
            "suggestedExportDirectory" -> result.success(DEFAULT_EXPORT_DIRECTORY)
            "reveal" -> {
                reveal(args["path"] as? String)
                result.success(null)
            }
            "inspect", "decode", "export", "expandPhotoInputs", "readPreferences",
            "writePreferences", "saveTemplate",
            -> worker.execute {
                try {
                    val value: Any? = when (call.method) {
                        "inspect" -> inspect(args["path"] as? String ?: "")
                        "decode" -> decode(
                            args["path"] as? String ?: "",
                            (args["edge"] as? Number)?.toInt(),
                            args["scratch"] as? String,
                        )
                        "export" -> export(args)
                        "expandPhotoInputs" -> expandPhotoInputs(
                            (args["paths"] as? List<*>)?.filterIsInstance<String>() ?: emptyList(),
                            args["recursive"] as? Boolean ?: true,
                        )
                        "readPreferences" -> prefs.getString("workspace-v1", null)
                        "writePreferences" -> {
                            val content = args["value"] as? String
                                ?: throw IllegalArgumentException("没有收到设置内容")
                            if (content.toByteArray(Charsets.UTF_8).size > 16_000_000) {
                                throw IllegalArgumentException("本地设置过大，无法保存")
                            }
                            prefs.edit().putString("workspace-v1", content).apply()
                            null
                        }
                        else -> saveTemplate(
                            args["directory"] as? String ?: "",
                            args["name"] as? String ?: "",
                            args["content"] as? String ?: "",
                        )
                    }
                    main.post { result.success(value) }
                } catch (e: Throwable) {
                    main.post { result.error("photo_io", e.message ?: e.javaClass.simpleName, null) }
                }
            }
            else -> result.notImplemented()
        }
    }

    // ---------------------------------------------------------------- picking

    private fun choose(request: Int, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("photo_io", "已有文件选择器打开", null)
            return
        }
        val intent = when (request) {
            REQ_DIRECTORY -> Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            REQ_LOGO -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/png"
            }
            REQ_PRESETS -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain"))
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            }
            else -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
                putExtra(
                    Intent.EXTRA_MIME_TYPES,
                    arrayOf("image/jpeg", "image/png", "image/heic", "image/heif"),
                )
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            }
        }
        intent.addFlags(
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
        )
        pending = request to result
        try {
            activity.startActivityForResult(intent, request)
        } catch (e: Throwable) {
            pending = null
            result.error("photo_io", "无法打开文件选择器：${e.message}", null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val entry = pending ?: return false
        if (entry.first != requestCode) return false
        pending = null
        val result = entry.second
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(if (requestCode == REQ_PHOTOS || requestCode == REQ_PRESETS) emptyList<String>() else null)
            return true
        }
        val uris = collectUris(data)
        try {
            when (requestCode) {
                REQ_DIRECTORY -> {
                    val tree = data.data
                    if (tree == null) {
                        result.success(null)
                    } else {
                        persist(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                        result.success(tree.toString())
                    }
                }
                REQ_LOGO -> {
                    val uri = uris.firstOrNull()
                    if (uri == null) {
                        result.success(null)
                    } else {
                        persist(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        result.success(copyToCache(uri, "logo", ".png"))
                    }
                }
                REQ_PRESETS -> {
                    val paths = uris.mapNotNull { copyToCache(it, "preset", ".json") }
                    result.success(paths)
                }
                else -> {
                    uris.forEach { persist(it, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
                    result.success(uris.map { it.toString() })
                }
            }
        } catch (e: Throwable) {
            result.error("photo_io", e.message ?: "文件选择失败", null)
        }
        return true
    }

    private fun collectUris(data: Intent): List<Uri> {
        val clip: ClipData? = data.clipData
        if (clip != null) {
            val uris = ArrayList<Uri>(clip.itemCount)
            for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
            if (uris.isNotEmpty()) return uris
        }
        return listOfNotNull(data.data)
    }

    private fun persist(uri: Uri, flags: Int) {
        try {
            activity.contentResolver.takePersistableUriPermission(uri, flags)
        } catch (_: Throwable) {
            // Some providers grant only a transient read; the import still works.
        }
    }

    private fun copyToCache(uri: Uri, prefix: String, extension: String): String? {
        val target = File.createTempFile("mat-$prefix-", extension, activity.cacheDir)
        val input = activity.contentResolver.openInputStream(uri) ?: return null
        input.use { source ->
            FileOutputStream(target).use { sink -> source.copyTo(sink) }
        }
        return target.absolutePath
    }

    // ------------------------------------------------------------------ files

    private fun toUri(path: String): Uri =
        if (path.startsWith("content://") || path.startsWith("file://")) Uri.parse(path)
        else Uri.fromFile(File(path))

    private fun openInput(path: String): InputStream {
        val uri = toUri(path)
        return if (uri.scheme == "file") FileInputStream(File(uri.path!!))
        else activity.contentResolver.openInputStream(uri)
            ?: throw IllegalArgumentException("无法读取文件")
    }

    private fun displayName(uri: Uri): String? {
        if (uri.scheme == "file") return uri.lastPathSegment
        activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0) return cursor.getString(index)
                }
            }
        return uri.lastPathSegment
    }

    private fun exifOf(path: String): ExifInterface? = try {
        openInput(path).use { ExifInterface(it) }
    } catch (_: Throwable) {
        null
    }

    private fun orientedSize(path: String): Pair<Int, Int> {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        openInput(path).use { BitmapFactory.decodeStream(it, null, options) }
        var width = options.outWidth
        var height = options.outHeight
        if (width <= 0 || height <= 0) throw IllegalArgumentException("无法读取图片，或不是 JPEG、PNG、HEIC／HEIF")
        val orientation = exifOf(path)?.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1) ?: 1
        if (orientation in 5..8) {
            val swap = width
            width = height
            height = swap
        }
        return width to height
    }

    // ---------------------------------------------------------------- inspect

    private fun inspect(path: String): Map<String, Any?> {
        if (path.isEmpty()) throw IllegalArgumentException("没有收到文件路径")
        val (width, height) = orientedSize(path)
        if (width > 65535 || height > 65535 || width.toLong() * height > 80_000_000L) {
            throw IllegalArgumentException("照片尺寸无效，或超出 8000 万像素的处理上限")
        }
        val exif = exifOf(path) ?: throw IllegalArgumentException("无法读取图片，或不是 JPEG、PNG、HEIC／HEIF")
        val fields = HashMap<String, String>()
        val make = text(exif.getAttribute(ExifInterface.TAG_MAKE))
        val model = text(exif.getAttribute(ExifInterface.TAG_MODEL))
        if (make != null) fields["make"] = make
        if (model != null) {
            fields["camera"] = if (make != null && !model.lowercase(Locale.US).contains(make.lowercase(Locale.US))) {
                "$make $model"
            } else {
                model
            }
        } else if (make != null) {
            fields["camera"] = make
        }
        text(exif.getAttribute(ExifInterface.TAG_LENS_MODEL))?.let { fields["lens"] = it }
        positive(exif.getAttributeDouble(ExifInterface.TAG_FOCAL_LENGTH, 0.0))
            ?.let { fields["focal"] = "${decimal(it)} mm" }
        positive(exif.getAttributeDouble(ExifInterface.TAG_F_NUMBER, 0.0))
            ?.let { fields["aperture"] = "ƒ/${decimal(it)}" }
        positive(exif.getAttributeDouble(ExifInterface.TAG_EXPOSURE_TIME, 0.0))
            ?.let { fields["shutter"] = if (it < 1) "1/${decimal(1 / it)} s" else "${decimal(it)} s" }
        val iso = exif.getAttributeInt(ExifInterface.TAG_ISO_SPEED_RATINGS, 0)
        if (iso > 0) fields["iso"] = "ISO $iso"
        val date = text(exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL))
        if (date != null) fields["captureDate"] = date
        val bias = exif.getAttributeDouble(ExifInterface.TAG_EXPOSURE_BIAS_VALUE, Double.NaN)
        if (!bias.isNaN() && bias.isFinite()) fields["exposureBias"] = exposureBias(bias)
        when (exif.getAttributeInt(ExifInterface.TAG_WHITE_BALANCE, -1)) {
            0 -> fields["whiteBalance"] = "自动"
            1 -> fields["whiteBalance"] = "手动"
        }
        val flash = exif.getAttributeInt(ExifInterface.TAG_FLASH, -1)
        if (flash in 0..127) fields["flash"] = if (flash and 1 == 1) "已闪光" else "未闪光"
        val orientation = exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)
        if (orientation in 1..8) fields["orientation"] = orientation.toString()
        fields["pixelSize"] = "$width × $height px"
        val result = HashMap<String, Any?>()
        result["width"] = width
        result["height"] = height
        result["fields"] = fields
        result["hdr"] = false
        if (date != null) result["date"] = date
        val name = displayName(toUri(path))
        if (name != null) result["name"] = name
        return result
    }

    private fun text(value: String?): String? {
        val trimmed = value?.trim() ?: return null
        if (trimmed.isEmpty()) return null
        return trimmed.take(180)
    }

    private fun positive(value: Double): Double? =
        if (value.isFinite() && value > 0) value else null

    private fun decimal(value: Double): String =
        if (value.roundToInt().toDouble() == value) String.format(Locale.US, "%.0f", value)
        else String.format(Locale.US, "%.1f", value)

    private fun exposureBias(value: Double): String {
        if (value == 0.0) return "0 EV"
        var text = String.format(Locale.US, "%+.2f", value)
        while (text.endsWith("0") && text.contains('.')) text = text.dropLast(1)
        if (text.endsWith(".")) text = text.dropLast(1)
        return "$text EV"
    }

    // ----------------------------------------------------------------- decode

    private fun decode(path: String, edge: Int?, scratch: String?): Map<String, Any?> {
        if (path.isEmpty()) throw IllegalArgumentException("没有收到文件路径")
        val (width, height) = orientedSize(path)
        if (width > 65535 || height > 65535 || width.toLong() * height > 80_000_000L) {
            throw IllegalArgumentException("照片尺寸无效，或超出 8000 万像素的处理上限")
        }
        val largest = max(width, height)
        val limit = min(largest, max(1, edge ?: largest))
        val uri = toUri(path)
        val source = if (uri.scheme == "file") {
            ImageDecoder.createSource(File(uri.path!!))
        } else {
            ImageDecoder.createSource(activity.contentResolver, uri)
        }
        val bitmap = try {
            ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                decoder.isMutableRequired = false
                val infoLargest = max(info.size.width, info.size.height)
                if (limit < infoLargest) {
                    val scale = limit.toDouble() / infoLargest
                    decoder.setTargetSize(
                        max(1, (info.size.width * scale).roundToInt()),
                        max(1, (info.size.height * scale).roundToInt()),
                    )
                }
            }
        } catch (e: Throwable) {
            throw IllegalArgumentException("照片解码失败：${e.message}")
        }
        try {
            if (limit == largest && (bitmap.width != width || bitmap.height != height)) {
                throw IllegalArgumentException("解码尺寸与原图不一致，已跳过以避免降低分辨率")
            }
            val bytes = bitmapToRgba(bitmap)
            val out = HashMap<String, Any?>()
            out["width"] = bitmap.width
            out["height"] = bitmap.height
            if (scratch != null && bytes.size > 16 * 1024 * 1024) {
                val folder = File(scratch)
                if (folder.isDirectory) {
                    val raw = File(folder, "pixels.rgba")
                    FileOutputStream(raw).use { it.write(bytes) }
                    out["fileBacked"] = true
                    return out
                }
            }
            out["pixels"] = bytes
            return out
        } finally {
            bitmap.recycle()
        }
    }

    private fun bitmapToRgba(bitmap: Bitmap): ByteArray {
        val width = bitmap.width
        val height = bitmap.height
        val out = ByteArray(width * height * 4)
        val row = IntArray(width)
        var offset = 0
        for (y in 0 until height) {
            bitmap.getPixels(row, 0, width, 0, y, width, 1)
            for (x in 0 until width) {
                val pixel = row[x]
                out[offset++] = (pixel shr 16 and 0xFF).toByte()
                out[offset++] = (pixel shr 8 and 0xFF).toByte()
                out[offset++] = (pixel and 0xFF).toByte()
                out[offset++] = (pixel shr 24 and 0xFF).toByte()
            }
        }
        return out
    }

    // ----------------------------------------------------------------- export

    private fun export(args: Map<*, *>): String {
        val rawPath = args["raw"] as? String ?: throw IllegalArgumentException("没有收到文件路径")
        val sourcePath = args["source"] as? String ?: throw IllegalArgumentException("没有收到文件路径")
        val directory = args["directory"] as? String ?: throw IllegalArgumentException("没有收到文件路径")
        val width = (args["width"] as? Number)?.toInt() ?: 0
        val height = (args["height"] as? Number)?.toInt() ?: 0
        if (width <= 0 || height <= 0 || width > 16384 || height > 16384 ||
            width.toLong() * height > 80_000_000L
        ) {
            throw IllegalArgumentException("导出尺寸超过当前支持的范围")
        }
        val format = (args["format"] as? String) ?: "jpeg"
        val extension = when (format) {
            "jpeg" -> "jpg"
            "png" -> "png"
            "heic" -> "heic"
            "tiff" -> throw IllegalArgumentException("本机系统不支持编码 TIFF")
            else -> throw IllegalArgumentException("不支持的成片格式")
        }
        val mime = when (format) {
            "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            else -> "image/heic"
        }
        val quality = min(100, max(55, (args["jpegQuality"] as? Number)?.toInt() ?: 95))
        val expected = width.toLong() * height * 4L
        val rawFile = File(rawPath)
        if (!rawFile.isFile || rawFile.length() != expected) {
            throw IllegalArgumentException("成片缓冲区不完整")
        }
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            DataInputStream(FileInputStream(rawFile).buffered()).use { input ->
                val buffer = ByteArray(width * 4)
                val row = IntArray(width)
                for (y in 0 until height) {
                    input.readFully(buffer)
                    var i = 0
                    var o = 0
                    while (i < width) {
                        val r = buffer[o].toInt() and 0xFF
                        val g = buffer[o + 1].toInt() and 0xFF
                        val b = buffer[o + 2].toInt() and 0xFF
                        val a = buffer[o + 3].toInt() and 0xFF
                        row[i] = (a shl 24) or (r shl 16) or (g shl 8) or b
                        i++
                        o += 4
                    }
                    bitmap.setPixels(row, 0, width, 0, y, width, 1)
                }
            }
            val temp = File.createTempFile("mat-export-", ".$extension", activity.cacheDir)
            try {
                when (format) {
                    "png" -> FileOutputStream(temp).use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
                    "heic" -> writeHeic(bitmap, temp, quality)
                    else -> FileOutputStream(temp).use {
                        bitmap.compress(Bitmap.CompressFormat.JPEG, quality, it)
                    }
                }
                if (args["preserve"] as? Boolean == true && format != "png") {
                    if (format == "jpeg") spliceExif(sourcePath, temp) else copyExif(sourcePath, temp)
                }
                val stem = outputStem(args, sourcePath)
                return store(temp, directory, "$stem.$extension", mime)
            } finally {
                temp.delete()
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun writeHeic(bitmap: Bitmap, target: File, quality: Int) {
        val writer = HeifWriter.Builder(
            target.absolutePath,
            bitmap.width,
            bitmap.height,
            HeifWriter.INPUT_MODE_BITMAP,
        ).setQuality(quality).setMaxImages(1).build()
        writer.start()
        writer.addBitmap(bitmap)
        writer.stop(20_000)
        writer.close()
    }

    private fun copyExif(sourcePath: String, target: File) {
        try {
            val source = exifOf(sourcePath) ?: return
            val destination = ExifInterface(target)
            var changed = false
            for (tag in PRESERVED_TAGS) {
                val value = source.getAttribute(tag) ?: continue
                destination.setAttribute(tag, value)
                changed = true
            }
            // androidx drops rationals that came back as decimal strings, so
            // rewrite them from the numeric value as explicit num/den pairs.
            for (tag in RATIONAL_TAGS) {
                val value = source.getAttributeDouble(tag, Double.NaN)
                if (!value.isFinite()) continue
                destination.setAttribute(tag, rational(value))
                changed = true
            }
            if (changed) destination.saveAttributes()
        } catch (_: Throwable) {
            // Metadata is best effort; the encoded frame itself stays valid.
        }
    }

    /**
     * Copy the source EXIF APP1 segment into [target] verbatim, minus the GPS
     * IFD pointer. androidx ExifInterface silently drops rational tags (focal
     * length, aperture, exposure) when rewriting, so byte splicing keeps the
     * frame metadata identical to the original.
     */
    private fun spliceExif(sourcePath: String, target: File) {
        try {
            val source = openInput(sourcePath).use { it.readBytes() }
            val segment = exifSegment(source) ?: return
            val patched = withoutGps(segment)
            val dest = target.readBytes()
            if (dest.size < 4 || dest[0] != 0xFF.toByte() || dest[1] != 0xD8.toByte()) return
            val out = java.io.ByteArrayOutputStream(dest.size + patched.size)
            out.write(dest, 0, 2)
            out.write(patched)
            var i = 2
            while (i < dest.size - 1) {
                if (dest[i] != 0xFF.toByte()) {
                    out.write(dest, i, dest.size - i)
                    break
                }
                val marker = dest[i + 1].toInt() and 0xFF
                if (marker == 0xD8 || marker == 0x01 || marker in 0xD0..0xD7) {
                    out.write(dest, i, 2)
                    i += 2
                    continue
                }
                if (marker == 0xDA || i + 4 > dest.size) {
                    out.write(dest, i, dest.size - i)
                    break
                }
                val length = ((dest[i + 2].toInt() and 0xFF) shl 8) or (dest[i + 3].toInt() and 0xFF)
                val total = 2 + length
                if (marker == 0xE0 || marker == 0xE1) {
                    i += total
                    continue
                }
                out.write(dest, i, min(total, dest.size - i))
                i += total
            }
            target.writeBytes(out.toByteArray())
        } catch (_: Throwable) {
            // Metadata is best effort; the encoded frame itself stays valid.
        }
    }

    private fun exifSegment(data: ByteArray): ByteArray? {
        var i = 2
        while (i + 4 <= data.size) {
            if (data[i] != 0xFF.toByte()) return null
            val marker = data[i + 1].toInt() and 0xFF
            val length = ((data[i + 2].toInt() and 0xFF) shl 8) or (data[i + 3].toInt() and 0xFF)
            if (marker == 0xE1 && i + 10 <= data.size &&
                data[i + 4] == 'E'.code.toByte() && data[i + 5] == 'x'.code.toByte() &&
                data[i + 6] == 'i'.code.toByte() && data[i + 7] == 'f'.code.toByte()
            ) {
                val end = min(data.size, i + 2 + length)
                return data.copyOfRange(i, end)
            }
            if (marker == 0xDA || marker == 0xD9) return null
            i += 2 + length
        }
        return null
    }

    private fun withoutGps(segment: ByteArray): ByteArray {
        val copy = segment.copyOf()
        val tiff = 10
        if (copy.size < tiff + 8) return copy
        val little = copy[tiff] == 'I'.code.toByte() && copy[tiff + 1] == 'I'.code.toByte()
        fun u16(at: Int): Int =
            if (little) (copy[at].toInt() and 0xFF) or ((copy[at + 1].toInt() and 0xFF) shl 8)
            else ((copy[at].toInt() and 0xFF) shl 8) or (copy[at + 1].toInt() and 0xFF)
        fun u32(at: Int): Int {
            val a = copy[at].toInt() and 0xFF
            val b = copy[at + 1].toInt() and 0xFF
            val c = copy[at + 2].toInt() and 0xFF
            val d = copy[at + 3].toInt() and 0xFF
            return if (little) a or (b shl 8) or (c shl 16) or (d shl 24)
            else (a shl 24) or (b shl 16) or (c shl 8) or d
        }
        val ifd0 = u32(tiff + 4)
        if (ifd0 <= 0 || tiff + ifd0 + 2 > copy.size) return copy
        val count = u16(tiff + ifd0)
        for (index in 0 until count) {
            val entry = tiff + ifd0 + 2 + index * 12
            if (entry + 12 > copy.size) break
            if (u16(entry) == 0x8825) {
                // Keep the entry but point it at nothing so readers see no GPS.
                for (k in 8..11) copy[entry + k] = 0
            }
        }
        return copy
    }

    private fun rational(value: Double): String {
        val denominator = 10000L
        val numerator = Math.round(value * denominator)
        return "$numerator/$denominator"
    }

    private fun outputStem(args: Map<*, *>, sourcePath: String): String {
        val original = (displayName(toUri(sourcePath)) ?: "Mat")
            .substringBeforeLast('.')
            .take(64)
        val suffix = sanitized(args["filenameSuffix"] as? String, 20)
        val tail = if (suffix == null) "" else "-$suffix"
        val baseLimit = 196 - tail.toByteArray(Charsets.UTF_8).size
        val base = sanitized(args["filenameStem"] as? String, baseLimit)
            ?: sanitized("$original-framed", baseLimit)
            ?: "Mat-framed"
        return base + tail
    }

    private fun sanitized(raw: String?, maxBytes: Int = 196): String? {
        if (raw == null) return null
        val cleaned = raw
            .map { if (it.isISOControl() || it == '/' || it == '\\' || it == ':') '-' else it }
            .joinToString("")
            .trim { it.isWhitespace() || it == '.' }
        if (cleaned.isEmpty()) return null
        var result = ""
        var bytes = 0
        for (part in cleaned) {
            val length = part.toString().toByteArray(Charsets.UTF_8).size
            if (bytes + length > maxBytes) break
            result += part
            bytes += length
        }
        return result.ifEmpty { null }
    }

    // ------------------------------------------------------------- destination

    private fun store(source: File, directory: String, name: String, mime: String): String {
        if (directory.startsWith("content://tree/")) {
            val tree = DocumentFile.fromTreeUri(activity, Uri.parse(directory))
                ?: throw IllegalArgumentException("无法写入目标文件夹，请检查权限和磁盘空间")
            var candidate = name
            var index = 1
            while (tree.findFile(candidate) != null && index < 10_000) {
                index++
                val stem = name.substringBeforeLast('.')
                val ext = name.substringAfterLast('.', "")
                candidate = "$stem-$index.$ext"
            }
            val document = tree.createFile(mime, candidate)
                ?: throw IllegalArgumentException("无法写入目标文件夹，请检查权限和磁盘空间")
            activity.contentResolver.openOutputStream(document.uri).use { sink ->
                if (sink == null) throw IllegalArgumentException("无法写入目标文件夹，请检查权限和磁盘空间")
                FileInputStream(source).use { it.copyTo(sink) }
            }
            return document.name ?: candidate
        }
        val collection = if (mime.startsWith("image/")) {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Downloads.EXTERNAL_CONTENT_URI
        }
        val relative = if (mime.startsWith("image/")) directory else "Download/Mat"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val resolver = activity.contentResolver
        val uri = resolver.insert(collection, values)
            ?: throw IllegalArgumentException("无法写入目标文件夹，请检查权限和磁盘空间")
        resolver.openOutputStream(uri).use { sink ->
            if (sink == null) throw IllegalArgumentException("无法写入目标文件夹，请检查权限和磁盘空间")
            FileInputStream(source).use { it.copyTo(sink) }
        }
        val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
        resolver.update(uri, done, null, null)
        return "$relative/$name"
    }

    private fun saveTemplate(directory: String, name: String, content: String): String {
        if (content.isEmpty()) throw IllegalArgumentException("没有收到模板内容")
        val stem = sanitized(name, 120) ?: "Mat 模板"
        val temp = File.createTempFile("mat-template-", ".json", activity.cacheDir)
        try {
            temp.writeText(content, Charsets.UTF_8)
            return store(temp, directory, "$stem.mat-template.json", "application/json")
        } finally {
            temp.delete()
        }
    }

    // --------------------------------------------------------------- listing

    private fun expandPhotoInputs(paths: List<String>, recursive: Boolean): List<String> {
        if (paths.size > 1024) throw IllegalArgumentException("一次最多可以导入 1024 个文件")
        val expanded = ArrayList<String>()
        val seen = HashSet<String>()
        for (path in paths) {
            if (path.isEmpty()) continue
            if (!path.startsWith("content://tree/")) {
                if (seen.add(path)) expanded.add(path)
                continue
            }
            val tree = DocumentFile.fromTreeUri(activity, Uri.parse(path)) ?: continue
            val matched = ArrayList<String>()
            collect(tree, recursive, matched)
            matched.sort()
            for (item in matched) {
                if (!seen.add(item)) continue
                if (expanded.size >= 1024) {
                    throw IllegalArgumentException("文件夹中的照片太多，一次最多可导入 1024 张")
                }
                expanded.add(item)
            }
        }
        return expanded
    }

    private fun collect(folder: DocumentFile, recursive: Boolean, into: MutableList<String>) {
        for (child in folder.listFiles()) {
            if (child.isDirectory) {
                if (recursive) collect(child, true, into)
                continue
            }
            val name = child.name ?: continue
            val extension = name.substringAfterLast('.', "").lowercase(Locale.US)
            if (!PHOTO_EXTENSIONS.contains(extension)) continue
            if (into.size >= 1024) {
                throw IllegalArgumentException("文件夹中的照片太多，一次最多可导入 1024 张")
            }
            into.add(child.uri.toString())
        }
    }

    // ---------------------------------------------------------------- reveal

    private fun reveal(path: String?) {
        if (path.isNullOrEmpty()) return
        val intent = if (path.startsWith("content://")) {
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(Uri.parse(path), "image/*")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        } else {
            // A MediaStore relative folder: open the gallery so the user sees
            // the exported frames next to the rest of their photos.
            Intent(Intent.ACTION_VIEW).apply { type = "image/*" }
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            activity.startActivity(intent)
        } catch (_: Throwable) {
            // No viewer installed; exporting already succeeded.
        }
    }
}
