package com.ilovelawyer.ilovelawyer_mobile

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.telephony.TelephonyManager
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    private class Export(
        val source: File,
        val id: String,
        val recheck: Boolean,
        val result: MethodChannel.Result,
        val canceled: AtomicBoolean = AtomicBoolean(false),
    )

    private lateinit var messenger: BinaryMessenger
    private var pending: Export? = null
    private val saveRequest = 0x4e31

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        messenger = flutterEngine.dartExecutor.binaryMessenger
        // A web page in the browser, such as the source an AI reply cites. Web addresses only.
        MethodChannel(messenger, "ilovelawyer/browser").setMethodCallHandler { call, result ->
            val url = Uri.parse(call.argument<String>("url") ?: "")
            if (call.method != "open") {
                result.notImplemented()
            } else if (url.scheme != "https" && url.scheme != "http") {
                result.success(false)
            } else {
                try {
                    startActivity(
                        Intent(Intent.ACTION_VIEW, url).addCategory(Intent.CATEGORY_BROWSABLE),
                    )
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
        }
        // Where the phone is, for the first run's region: the mobile network's country and the
        // time zone. Neither needs a permission or goes online.
        MethodChannel(messenger, "ilovelawyer/region").setMethodCallHandler { call, result ->
            if (call.method != "signals") {
                result.notImplemented()
            } else {
                val telephony = getSystemService(TELEPHONY_SERVICE) as? TelephonyManager
                result.success(
                    mapOf(
                        "network" to runCatching { telephony?.networkCountryIso }.getOrNull(),
                        "timeZone" to TimeZone.getDefault().id,
                    ),
                )
            }
        }
        // The phone's email app, on its inbox: where a code or a reset link arrives.
        MethodChannel(messenger, "ilovelawyer/mail").setMethodCallHandler { call, result ->
            if (call.method != "inbox") {
                result.notImplemented()
            } else {
                try {
                    startActivity(
                        Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_EMAIL)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
        }
        // A whole folder for the Files sheet: the system folder picker, then copies of its files
        // (subfolders included, up to 200) in the cache, with the folder's name.
        MethodChannel(messenger, "ilovelawyer/folder").setMethodCallHandler { call, result ->
            if (call.method != "pickFolder") {
                result.notImplemented()
            } else if (folderResult != null) {
                result.error("folder_busy", "A folder is already being picked.", null)
            } else {
                try {
                    folderResult = result
                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), folderRequest)
                } catch (e: Exception) {
                    folderResult = null
                    result.success(null)
                }
            }
        }
        // The system share sheet for a line of text, such as a lawyer invite link.
        MethodChannel(messenger, "ilovelawyer/share").setMethodCallHandler { call, result ->
            val text = call.argument<String>("text")
            if (call.method != "text") {
                result.notImplemented()
            } else if (text.isNullOrEmpty()) {
                result.error("share_unavailable", "Nothing to share.", null)
            } else {
                try {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, text)
                    }
                    startActivity(Intent.createChooser(send, null))
                    result.success(true)
                } catch (e: Exception) {
                    result.error("share_unavailable", e.message, null)
                }
            }
        }
        MethodChannel(messenger, "ilovelawyer/evidence_export")
            .setMethodCallHandler { call, result ->
                if (call.method == "cancel") {
                    pending?.takeIf { it.id == call.argument<String>("id") }?.canceled?.set(true)
                    result.success(null)
                    return@setMethodCallHandler
                }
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
                    val id = requireNotNull(call.argument<String>("id"))
                    startActivityForResult(create, saveRequest)
                    pending = Export(source, id, call.argument<Boolean>("recheck") == true, result)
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
        val export = pending ?: return
        val destination = data?.data
        if (resultCode != Activity.RESULT_OK || destination == null) {
            pending = null
            export.result.success(false)
            return
        }
        if (export.canceled.get()) {
            finishExport(export, destination, allowed = false)
        } else if (export.recheck) {
            // Authenticate again after the picker returns, before writing any bytes.
            MethodChannel(messenger, "ilovelawyer/evidence_export/${export.id}")
                .invokeMethod("authorize", null, object : MethodChannel.Result {
                    override fun success(result: Any?) = finishExport(export, destination, result == true)
                    override fun error(code: String, message: String?, details: Any?) =
                        finishExport(export, destination, allowed = false)
                    override fun notImplemented() = finishExport(export, destination, allowed = false)
                })
        } else {
            finishExport(export, destination, allowed = true)
        }
    }

    private fun finishExport(export: Export, destination: Uri, allowed: Boolean) {
        Thread {
            val saved = if (allowed && !export.canceled.get()) {
                runCatching { copyExport(export, destination) }.isSuccess
            } else {
                deleteDestination(destination)
                false
            }
            runOnUiThread {
                pending = null
                if (saved) export.result.success(true)
                else if (!allowed || export.canceled.get()) export.result.success(false)
                else export.result.error("save_failed", "Could not save file.", null)
            }
        }.start()
    }

    private fun copyFolder(tree: Uri): Map<String, Any> {
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        val rootUri = DocumentsContract.buildDocumentUriUsingTree(tree, rootId)
        var name = "Folder"
        contentResolver.query(
            rootUri, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null,
        )?.use { if (it.moveToFirst()) name = it.getString(0) ?: name }
        val target = File(cacheDir, "folder-upload-${System.currentTimeMillis()}").apply { mkdirs() }
        val files = mutableListOf<Map<String, String>>()
        val queue = ArrayDeque(listOf(rootId to ""))
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        while (queue.isNotEmpty() && files.size < 200) {
            val (parent, prefix) = queue.removeFirst()
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent)
            contentResolver.query(children, columns, null, null, null)?.use { cursor ->
                while (cursor.moveToNext() && files.size < 200) {
                    val id = cursor.getString(0)
                    val display = cursor.getString(1) ?: continue
                    if (cursor.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) {
                        queue.add(id to "$prefix$display/")
                        continue
                    }
                    if (display.startsWith(".")) continue
                    val safe = display.replace(Regex("[\\\\/:*?\"<>|]"), "_")
                    val out = File(target, "${files.size}-$safe")
                    val uri = DocumentsContract.buildDocumentUriUsingTree(tree, id)
                    contentResolver.openInputStream(uri)?.use { input ->
                        out.outputStream().use { input.copyTo(it) }
                    } ?: continue
                    files.add(mapOf("path" to out.path, "name" to display, "relative" to "$prefix$display"))
                }
            }
        }
        return mapOf("name" to name, "files" to files)
    }

    private fun deleteDestination(destination: Uri) {
        if (destination.scheme == "content") {
            runCatching { DocumentsContract.deleteDocument(contentResolver, destination) }
        }
    }

    private fun copyExport(export: Export, destination: Uri) {
        require(destination.scheme == "content")
        try {
            export.source.inputStream().use { input ->
                val stream = contentResolver.openOutputStream(destination, "w") ?: throw IOException()
                stream.use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        if (export.canceled.get() || !export.source.exists()) throw IOException()
                        val count = input.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                    }
                }
            }
            if (export.canceled.get()) throw IOException()
        } catch (e: Exception) {
            deleteDestination(destination)
            throw e
        }
    }
}
