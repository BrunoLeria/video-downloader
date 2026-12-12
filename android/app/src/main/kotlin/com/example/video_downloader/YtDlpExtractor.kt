package com.example.video_downloader

import android.content.Context
import android.util.Log
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLException
import com.yausername.youtubedl_android.YoutubeDLRequest
import org.json.JSONArray
import org.json.JSONObject

/**
 * Extracts media with the yt-dlp copy bundled by youtubedl-android.
 *
 * Instagram changes its pages often, so the bundled yt-dlp is replaced with the
 * latest stable release at most once per [UPDATE_INTERVAL_MS].
 */
class YtDlpExtractor(context: Context) {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun extract(url: String): Map<String, Any?> {
        ensureReady()
        val json = try {
            runYtDlp(url)
        } catch (error: YoutubeDLException) {
            throw mapError(error)
        }
        return toPayload(json)
    }

    @Synchronized
    private fun ensureReady() {
        try {
            YoutubeDL.getInstance().init(appContext)
        } catch (error: YoutubeDLException) {
            throw MediaExtractException(
                "INIT_FAILED",
                "Não foi possível iniciar o yt-dlp: ${error.message}",
            )
        }
        updateIfStale()
    }

    private fun updateIfStale() {
        val now = System.currentTimeMillis()
        val lastCheck = prefs.getLong(KEY_LAST_UPDATE_CHECK, 0L)
        if (now - lastCheck < UPDATE_INTERVAL_MS) {
            return
        }
        try {
            val status = YoutubeDL.getInstance().updateYoutubeDL(
                appContext,
                YoutubeDL.UpdateChannel.STABLE,
            )
            Log.i(TAG, "yt-dlp update: $status (${YoutubeDL.getInstance().versionName(appContext)})")
            prefs.edit().putLong(KEY_LAST_UPDATE_CHECK, now).apply()
        } catch (error: Exception) {
            // Offline or GitHub unavailable: keep using the current copy and retry next time.
            Log.w(TAG, "yt-dlp update failed", error)
        }
    }

    private fun runYtDlp(url: String): JSONObject {
        val request = YoutubeDLRequest(url).apply {
            addOption("--dump-single-json")
            addOption("--no-warnings")
            if (InstagramSession.isLoggedIn(appContext)) {
                addOption("--cookies", InstagramSession.cookieFile(appContext).absolutePath)
            }
        }
        val response = YoutubeDL.getInstance().execute(request)
        return JSONObject(response.out)
    }

    private fun toPayload(root: JSONObject): Map<String, Any?> {
        // Carousel posts come back as a playlist; collect formats from every entry.
        val items = root.optJSONArray("entries")?.objects() ?: listOf(root)
        val first = items.firstOrNull() ?: root

        val seenUrls = mutableSetOf<String>()
        val options = items
            .flatMap { item -> downloadableFormats(item) }
            .sortedWith(
                compareByDescending<JSONObject> { it.optInt("height", 0) }
                    .thenByDescending { it.optDouble("tbr", 0.0).takeUnless(Double::isNaN) ?: 0.0 },
            )
            .filter { seenUrls.add(it.getString("url")) }
            .map { format ->
                val height = format.optInt("height", 0)
                val bytes = format.optLong("filesize", 0L)
                    .takeIf { it > 0 }
                    ?: format.optLong("filesize_approx", 0L).takeIf { it > 0 }
                mapOf(
                    "type" to "video",
                    "format" to (format.nonBlank("ext") ?: "mp4"),
                    "quality" to if (height > 0) "${height}p" else "Original",
                    "url" to format.getString("url"),
                    "estimatedBytes" to bytes,
                    "sizeLabel" to null,
                )
            }

        if (options.isEmpty()) {
            throw MediaExtractException(
                "NO_MEDIA",
                "O yt-dlp não encontrou um vídeo com áudio que possa ser baixado diretamente.",
            )
        }

        val title = root.nonBlank("title") ?: first.nonBlank("title") ?: "Mídia do Instagram"
        val author = root.nonBlank("uploader")
            ?: root.nonBlank("channel")
            ?: first.nonBlank("uploader")
            ?: "Desconhecido"
        val thumbnail = root.nonBlank("thumbnail") ?: first.nonBlank("thumbnail") ?: ""
        val duration = root.optDouble("duration").takeUnless(Double::isNaN)
            ?: first.optDouble("duration").takeUnless(Double::isNaN)
            ?: 0.0

        return mapOf(
            "title" to title,
            "author" to author,
            "thumbnail" to thumbnail,
            "durationSeconds" to duration.toInt(),
            "options" to options,
        )
    }

    /**
     * The app downloads a single URL without ffmpeg, so only progressive formats
     * that carry both video and audio are usable. yt-dlp marks a missing stream
     * with "none"; an absent codec field means unknown, which Instagram uses for
     * its progressive MP4s.
     */
    private fun downloadableFormats(item: JSONObject): List<JSONObject> {
        val formats = item.optJSONArray("formats")?.objects()
            ?: listOf(item).filter { it.has("url") }
        return formats.filter { format ->
            val url = format.nonBlank("url").orEmpty()
            val protocol = format.nonBlank("protocol") ?: "https"
            (url.startsWith("https://") || url.startsWith("http://")) &&
                (protocol == "https" || protocol == "http") &&
                format.nonBlank("vcodec") != "none" &&
                format.nonBlank("acodec") != "none"
        }
    }

    private fun mapError(error: YoutubeDLException): MediaExtractException {
        val stderr = error.message.orEmpty()
        val message = stderr.lineSequence()
            .map(String::trim)
            .lastOrNull { it.startsWith("ERROR:") }
            ?.removePrefix("ERROR:")
            ?.trim()
            ?: stderr.trim().ifEmpty { "Falha desconhecida do yt-dlp." }
        val lower = stderr.lowercase()
        return when {
            "rate-limit" in lower || "429" in lower -> MediaExtractException(
                "RATE_LIMITED",
                "O Instagram limitou temporariamente as solicitações. $message",
            )
            "login" in lower || "cookies" in lower || "not available" in lower ->
                MediaExtractException(
                    "LOGIN_REQUIRED",
                    if (InstagramSession.isLoggedIn(appContext)) {
                        "O Instagram recusou o acesso mesmo com sua conta conectada. $message"
                    } else {
                        "O Instagram não liberou este conteúdo sem login. $message"
                    },
                    mapOf("loggedIn" to InstagramSession.isLoggedIn(appContext)),
                )
            else -> MediaExtractException("EXTRACTION_FAILED", message)
        }
    }

    private fun JSONArray.objects(): List<JSONObject> =
        (0 until length()).mapNotNull { optJSONObject(it) }

    private fun JSONObject.nonBlank(key: String): String? =
        if (isNull(key)) null else optString(key).trim().takeIf { it.isNotEmpty() }

    private companion object {
        const val TAG = "YtDlpExtractor"
        const val PREFS_NAME = "yt_dlp_extractor"
        const val KEY_LAST_UPDATE_CHECK = "lastUpdateCheck"
        const val UPDATE_INTERVAL_MS = 24L * 60 * 60 * 1000
    }
}

class MediaExtractException(
    val code: String,
    message: String,
    val details: Any? = null,
) : Exception(message)
