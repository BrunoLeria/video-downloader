package com.example.video_downloader

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "video_downloader/instagram"
    private val executor = Executors.newCachedThreadPool()
    private val extractor by lazy { YtDlpExtractor(applicationContext) }
    private var pendingLogin: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        configureYtDlpChannel(flutterEngine)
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
                "isLoggedIn" -> result.success(InstagramSession.isLoggedIn(applicationContext))
                "login" -> {
                    if (pendingLogin != null) {
                        result.error("LOGIN_IN_PROGRESS", "O login já está aberto.", null)
                        return@setMethodCallHandler
                    }
                    pendingLogin = result
                    @Suppress("DEPRECATION")
                    startActivityForResult(
                        Intent(this, InstagramLoginActivity::class.java),
                        LOGIN_REQUEST_CODE,
                    )
                }
                "logout" -> InstagramSession.logout(applicationContext) {
                    runOnUiThread { result.success(null) }
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * yt-dlp for YouTube: `extract` lists the qualities, `download` downloads
     * and merges one of them (reporting `progress` back to Dart by id), and
     * `cancel` stops a download.
     */
    private fun configureYtDlpChannel(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, YTDLP_CHANNEL)
        channel.setMethodCallHandler { call, result ->
            val url = call.argument<String>("url")
            when (call.method) {
                "extract" -> {
                    if (url.isNullOrBlank() || !isYoutubeUrl(url)) {
                        result.error("INVALID_URL", "A URL não pertence ao YouTube.", null)
                        return@setMethodCallHandler
                    }
                    runInBackground(result) { extractor.extract(url) }
                }
                "download" -> {
                    val selector = call.argument<String>("selector")
                    val outputPath = call.argument<String>("outputPath")
                    val id = call.argument<String>("id")
                    if (url.isNullOrBlank() || !(isYoutubeUrl(url) || isInstagramUrl(url)) ||
                        selector.isNullOrBlank() || outputPath.isNullOrBlank() || id.isNullOrBlank()
                    ) {
                        result.error("INVALID_ARGUMENTS", "Parâmetros de download inválidos.", null)
                        return@setMethodCallHandler
                    }
                    runInBackground(result) {
                        extractor.download(url, selector, outputPath, id) { progress ->
                            runOnUiThread {
                                channel.invokeMethod("progress", mapOf("id" to id, "progress" to progress))
                            }
                        }
                    }
                }
                "cancel" -> {
                    val id = call.argument<String>("id")
                    result.success(id != null && extractor.cancel(id))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun runInBackground(result: MethodChannel.Result, work: () -> Any?) {
        executor.execute {
            try {
                val value = work()
                runOnUiThread { result.success(value) }
            } catch (error: MediaExtractException) {
                runOnUiThread { result.error(error.code, error.message, error.details) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("EXTRACTION_FAILED", error.message ?: "Falha no yt-dlp.", null)
                }
            }
        }
    }

    private fun isYoutubeUrl(rawUrl: String): Boolean {
        val host = Uri.parse(rawUrl).host?.lowercase() ?: return false
        return host == "youtu.be" || host == "youtube.com" || host.endsWith(".youtube.com")
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == LOGIN_REQUEST_CODE) {
            pendingLogin?.success(
                resultCode == RESULT_OK && InstagramSession.isLoggedIn(applicationContext),
            )
            pendingLogin = null
        }
    }

    private fun isInstagramUrl(rawUrl: String): Boolean {
        val host = Uri.parse(rawUrl).host?.lowercase() ?: return false
        return host == "instagram.com" || host.endsWith(".instagram.com")
    }

    private companion object {
        const val LOGIN_REQUEST_CODE = 4301
        const val YTDLP_CHANNEL = "video_downloader/ytdlp"
    }
}
