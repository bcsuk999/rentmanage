package com.example.rentmanage

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "rentmanage/whatsapp"
        private const val FILE_PROVIDER_SUFFIX = ".whatsapp_share"
        private val WHATSAPP_PACKAGES = listOf("com.whatsapp", "com.whatsapp.w4b")
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareImageToChat" -> {
                        val phone = call.argument<String>("phone")
                        val text = call.argument<String>("text")
                        val path = call.argument<String>("path")
                        if (phone.isNullOrBlank() || path.isNullOrBlank()) {
                            result.success(false)
                        } else {
                            result.success(shareImageToChat(phone, text, path))
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Hands [path] to WhatsApp as an image with [text] as its caption and the
     * chat's `jid` extra so WhatsApp opens that tenant's thread directly.
     *
     * WhatsApp only honours `jid` for numbers that already have a chat; for a
     * new number it falls back to its own contact picker. Returns false when
     * no WhatsApp package is installed or the intent cannot be started, so the
     * Dart side can fall back to the system share sheet.
     */
    private fun shareImageToChat(phone: String, text: String?, path: String): Boolean {
        val file = File(path)
        if (!file.exists()) return false
        val uri = FileProvider.getUriForFile(
            this,
            "$packageName$FILE_PROVIDER_SUFFIX",
            file,
        )
        for (pkg in WHATSAPP_PACKAGES) {
            if (!isInstalled(pkg)) continue
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                if (!text.isNullOrBlank()) putExtra(Intent.EXTRA_TEXT, text)
                // Undocumented WhatsApp extra: opens this chat when a thread
                // with the number already exists.
                putExtra("jid", "$phone@s.whatsapp.net")
                setPackage(pkg)
                clipData = ClipData.newRawUri("image", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            try {
                startActivity(intent)
                return true
            } catch (_: ActivityNotFoundException) {
                // Try the next WhatsApp package, if any.
            }
        }
        return false
    }

    private fun isInstalled(pkg: String): Boolean =
        packageManager.getLaunchIntentForPackage(pkg) != null
}
