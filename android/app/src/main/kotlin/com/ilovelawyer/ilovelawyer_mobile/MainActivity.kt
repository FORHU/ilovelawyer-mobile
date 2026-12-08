package com.ilovelawyer.ilovelawyer_mobile

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private var pending: Pair<File, MethodChannel.Result>? = null
    private val saveRequest = 0x4e31

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ilovelawyer/evidence_export")
            .setMethodCallHandler { call, result ->
                if (call.method != "save") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val source = File(call.argument<String>("path") ?: "").canonicalFile
                    val folder = source.parentFile
                    require(source.isFile && folder?.parentFile == cacheDir.canonicalFile &&
                        folder.name.startsWith("shared-evidence-") && source.name == call.argument<String>("name"))
                    check(pending == null)
                    val create = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(source.extension.lowercase())
                            ?: "application/octet-stream"
                        putExtra(Intent.EXTRA_TITLE, source.name)
                    }
                    startActivityForResult(create, saveRequest)
                    pending = source to result
                } catch (e: Exception) {
                    result.error("save_unavailable", "System Save is unavailable.", null)
                }
            }
    }

    @Deprecated("Activity result forwarded to Flutter plugins")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != saveRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val (source, result) = pending ?: return
        val destination = data?.data
        if (resultCode != Activity.RESULT_OK || destination == null) {
            pending = null
            result.success(false)
            return
        }
        // The picker grants write access to precisely the selected content URI.
        Thread {
            val saved = runCatching { copyExport(source, destination) }.isSuccess
            runOnUiThread {
                pending = null
                if (saved) result.success(true) else result.error("save_failed", "Could not save file.", null)
            }
        }.start()
    }

    private fun copyExport(source: File, destination: Uri) {
        require(destination.scheme == "content")
        try {
            source.inputStream().use { input ->
                val stream = contentResolver.openOutputStream(destination, "w") ?: throw IOException()
                stream.use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        if (!source.exists()) throw IOException()
                        val count = input.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                    }
                }
            }
        } catch (e: Exception) {
            runCatching { DocumentsContract.deleteDocument(contentResolver, destination) }
            throw e
        }
    }
}
