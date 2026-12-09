package com.example.video_downloader

import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "video_downloader/instagram"
    private val executor = Executors.newCachedThreadPool()
    private val extractor by lazy { YtDlpExtractor(applicationContext) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "extract" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank()) {
                        result.error("INVALID_URL", "A URL do Instagram é obrigatória.", null)
                        return@setMethodCallHandler
                    }
                    if (!isInstagramUrl(url)) {
                        result.error("INVALID_URL", "A URL não pertence ao Instagram.", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val payload = extractor.extract(url)
                            runOnUiThread { result.success(payload) }
                        } catch (error: MediaExtractException) {
                            runOnUiThread {
                                result.error(error.code, error.message, error.details)
                            }
                        } catch (error: Exception) {
                            runOnUiThread {
                                result.error(
                                    "EXTRACTION_FAILED",
                                    error.message ?: "Falha ao extrair o Instagram.",
                                    null,
                                )
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isInstagramUrl(rawUrl: String): Boolean {
        val host = Uri.parse(rawUrl).host?.lowercase() ?: return false
        return host == "instagram.com" || host.endsWith(".instagram.com")
    }
}
