package com.example.video_downloader

import android.content.Context
import android.net.Uri
import android.util.Log
import com.yausername.ffmpeg.FFmpeg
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
            throw mapError(error, isInstagram(url))
        }
        return if (json.optString("extractor_key").startsWith("Youtube")) {
            youtubePayload(json)
        } else {
            toPayload(json)
        }
    }

    /**
     * Downloads [url] to [outputPath] with yt-dlp, which merges separate video
     * and audio streams with ffmpeg. [selector] comes from an option built by
     * [youtubePayload]: "video:<res>" or "audio". [processId] lets [cancel]
     * stop the download; [onProgress] gets the overall progress from 0 to 1.
     */
    fun download(
        url: String,
        selector: String,
        outputPath: String,
        processId: String,
        onProgress: (Double) -> Unit,
    ): String {
        ensureReady()
        val isVideo = selector.startsWith("video:")
        if (isVideo) {
            ensureFfmpeg()
        }
        val request = YoutubeDLRequest(url).apply {
            addOption("--no-warnings")
            addOption("--socket-timeout", SOCKET_TIMEOUT_SECONDS)
            addOption("--no-playlist")
            addOption("--force-overwrites")
            addOption("-o", outputPath)
            if (isVideo) {
                val res = selector.removePrefix("video:").toIntOrNull() ?: DEFAULT_RES
                addOption("-f", "bv*+ba/b")
                // res is the smaller side, so it also fits vertical Shorts. H.264
                // and AAC in MP4 play everywhere the file may be shared.
                addOption("-S", "res:$res,vcodec:h264,acodec:m4a")
                addOption("--merge-output-format", "mp4")
            } else {
                addOption("-f", "ba[ext=m4a]/ba")
            }
            if (isInstagram(url) && InstagramSession.isLoggedIn(appContext)) {
                addOption("--cookies", InstagramSession.cookieFile(appContext).absolutePath)
            }
        }

        // A video download fetches the video stream, then the audio stream, and
        // reports 0-100% for each; weight them into one progress value.
        var part = 0
        var last = 0f
        val callback: (Float, Long, String) -> Unit = { percent, _, _ ->
            if (percent >= 0) {
                if (percent + 50 < last) part++
                last = percent
                val fraction = (percent / 100.0).coerceIn(0.0, 1.0)
                onProgress(
                    if (!isVideo) fraction
                    else if (part == 0) fraction * VIDEO_SHARE
                    else VIDEO_SHARE + fraction * (1 - VIDEO_SHARE),
                )
            }
        }
        try {
            YoutubeDL.getInstance().execute(request, processId, callback)
        } catch (error: YoutubeDL.CanceledException) {
            throw MediaExtractException("CANCELLED", "Download cancelado.")
        } catch (error: YoutubeDLException) {
            throw mapError(error, isInstagram(url))
        }
        if (!java.io.File(outputPath).isFile) {
            throw MediaExtractException("DOWNLOAD_FAILED", "O yt-dlp não gerou o arquivo esperado.")
        }
        return outputPath
    }

    fun cancel(processId: String): Boolean = YoutubeDL.getInstance().destroyProcessById(processId)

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

    /**
     * ffmpeg is only needed to merge video and audio, so it is unpacked on the
     * first such download instead of slowing down (or risking) extraction.
     */
    @Synchronized
    private fun ensureFfmpeg() {
        try {
            FFmpeg.getInstance().init(appContext)
        } catch (error: Throwable) {
            // init unpacks a zip; any failure there must not crash the app.
            Log.e(TAG, "ffmpeg init failed", error)
            throw MediaExtractException(
                "INIT_FAILED",
                "Não foi possível preparar o ffmpeg para juntar vídeo e áudio: ${error.message}",
            )
        }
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
            addOption("--socket-timeout", SOCKET_TIMEOUT_SECONDS)
            // Photo posts have no video formats. Without this flag yt-dlp stops
            // with "There is no video in this post"; with it, it still returns
            // the post, whose `thumbnail` is the original photo.
            addOption("--ignore-no-formats-error")
            if (isInstagram(url) && InstagramSession.isLoggedIn(appContext)) {
                addOption("--cookies", InstagramSession.cookieFile(appContext).absolutePath)
            }
        }
        val response = YoutubeDL.getInstance().execute(request)
        return JSONObject(response.out)
    }

    private fun toPayload(root: JSONObject): Map<String, Any?> {
        // Carousel posts come back as a playlist with one entry per photo or video.
        val items = root.optJSONArray("entries")?.objects() ?: listOf(root)
        val first = items.firstOrNull() ?: root
        val total = items.size

        val seenUrls = mutableSetOf<String>()
        val options = items.flatMapIndexed { index, item ->
            val number = index + 1
            if (isPhoto(item)) {
                listOfNotNull(photoOption(item, number, total))
            } else {
                videoOptions(item, number, total)
            }
        }.filter { seenUrls.add(it["url"] as String) }

        if (options.isEmpty()) {
            throw MediaExtractException(
                "NO_MEDIA",
                "O yt-dlp não encontrou um vídeo com áudio ou uma foto que possa ser baixada diretamente.",
            )
        }

        val author = root.nonBlank("uploader")
            ?: root.nonBlank("channel")
            ?: first.nonBlank("uploader")
            ?: "Desconhecido"
        val channel = root.nonBlank("channel") ?: first.nonBlank("channel")
        val onlyPhotos = options.all { it["type"] == "image" }
        // yt-dlp titles every post "Video by <user>", which is wrong for photos.
        val title = if (onlyPhotos && channel != null) {
            if (options.size > 1) "Fotos de @$channel" else "Foto de @$channel"
        } else {
            root.nonBlank("title") ?: first.nonBlank("title") ?: "Mídia do Instagram"
        }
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
     * YouTube serves video and audio as separate streams (many videos, such as
     * Shorts with dubbed audio, have no combined format at all), so each
     * option is a quality for yt-dlp to download and merge, not a direct URL.
     */
    private fun youtubePayload(root: JSONObject): Map<String, Any?> {
        val pageUrl = root.nonBlank("webpage_url") ?: root.nonBlank("original_url")
            ?: throw MediaExtractException("NO_MEDIA", "O yt-dlp não retornou o endereço do vídeo.")
        val formats = root.optJSONArray("formats")?.objects().orEmpty()
            .filter { (it.nonBlank("protocol") ?: "https") in setOf("https", "http") }
        val videos = formats.filter { it.nonBlank("vcodec").let { c -> c != null && c != "none" } }
        val audios = formats.filter {
            it.nonBlank("vcodec") == "none" && it.nonBlank("acodec").let { c -> c != null && c != "none" }
        }
        // The original track, not an automatic dub, in M4A when possible.
        val audio = audios.maxWithOrNull(
            compareBy<JSONObject> { it.optInt("language_preference", -1) }
                .thenBy { if (it.nonBlank("ext") == "m4a") 1 else 0 }
                .thenBy { it.optDouble("abr", 0.0).takeUnless(Double::isNaN) ?: 0.0 },
        )
        val audioBytes = audio?.sizeBytes() ?: 0L

        val options = videos
            .map { it to resolution(it) }
            .filter { (_, res) -> res in MIN_RES..DEFAULT_RES }
            .groupBy({ it.second }, { it.first })
            .toSortedMap(compareByDescending { it })
            .map { (res, sameRes) ->
                // Size of what -S picks: H.264 when available, else the largest.
                val video = sameRes.firstOrNull { it.nonBlank("vcodec")?.startsWith("avc1") == true }
                    ?: sameRes.maxByOrNull { it.sizeBytes() ?: 0L }
                val bytes = video?.sizeBytes()?.plus(audioBytes)
                mapOf(
                    "type" to "video",
                    "format" to "mp4",
                    "quality" to "${res}p",
                    "url" to pageUrl,
                    "estimatedBytes" to bytes,
                    "sizeLabel" to null,
                    "ytDlpSelector" to "video:$res",
                )
            }
            .take(MAX_VIDEO_OPTIONS)

        if (options.isEmpty()) {
            throw MediaExtractException("NO_MEDIA", "O yt-dlp não encontrou um vídeo que possa ser baixado.")
        }
        val audioOption = audio?.let {
            mapOf(
                "type" to "audio",
                "format" to if (it.nonBlank("ext") == "m4a") "m4a" else (it.nonBlank("ext") ?: "m4a"),
                "quality" to "Áudio",
                "url" to pageUrl,
                "estimatedBytes" to audioBytes.takeIf { size -> size > 0 },
                "sizeLabel" to null,
                "ytDlpSelector" to "audio",
            )
        }

        return mapOf(
            "title" to (root.nonBlank("title") ?: "Vídeo do YouTube"),
            "author" to (root.nonBlank("uploader") ?: root.nonBlank("channel") ?: "Desconhecido"),
            "thumbnail" to (root.nonBlank("thumbnail") ?: ""),
            "durationSeconds" to (root.optDouble("duration").takeUnless(Double::isNaN) ?: 0.0).toInt(),
            "options" to options + listOfNotNull(audioOption),
        )
    }

    /** The smaller side, so a vertical 1080x1920 Short counts as 1080p. */
    private fun resolution(format: JSONObject): Int {
        val width = format.optInt("width", 0)
        val height = format.optInt("height", 0)
        return if (width > 0 && height > 0) minOf(width, height) else height
    }

    private fun JSONObject.sizeBytes(): Long? =
        optLong("filesize", 0L).takeIf { it > 0 } ?: optLong("filesize_approx", 0L).takeIf { it > 0 }

    private fun isInstagram(url: String): Boolean {
        val host = Uri.parse(url).host?.lowercase() ?: return false
        return host == "instagram.com" || host.endsWith(".instagram.com")
    }

    /** A photo has no formats and no duration; a video without usable formats still has a duration. */
    private fun isPhoto(item: JSONObject): Boolean =
        (item.optJSONArray("formats")?.length() ?: 0) == 0 &&
            !item.has("url") &&
            item.optDouble("duration").isNaN()

    /** yt-dlp picks the largest, uncropped photo as `thumbnail`. */
    private fun photoOption(item: JSONObject, number: Int, total: Int): Map<String, Any?>? {
        val url = item.nonBlank("thumbnail")
            ?: item.optJSONArray("thumbnails")?.objects()?.lastOrNull()?.nonBlank("url")
            ?: return null
        return mapOf(
            "type" to "image",
            "format" to imageExtension(url),
            "quality" to if (total > 1) "Foto $number de $total" else "Original",
            "url" to url,
            "estimatedBytes" to null,
            "sizeLabel" to null,
            "item" to number,
        )
    }

    private fun videoOptions(item: JSONObject, number: Int, total: Int): List<Map<String, Any?>> =
        downloadableFormats(item)
            .sortedWith(
                compareByDescending<JSONObject> { it.optInt("height", 0) }
                    .thenByDescending { it.optDouble("tbr", 0.0).takeUnless(Double::isNaN) ?: 0.0 },
            )
            .map { format ->
                val height = format.optInt("height", 0)
                val bytes = format.optLong("filesize", 0L)
                    .takeIf { it > 0 }
                    ?: format.optLong("filesize_approx", 0L).takeIf { it > 0 }
                val quality = if (height > 0) "${height}p" else "Original"
                mapOf(
                    "type" to "video",
                    "format" to (format.nonBlank("ext") ?: "mp4"),
                    "quality" to if (total > 1) "Vídeo $number de $total • $quality" else quality,
                    "url" to format.getString("url"),
                    "estimatedBytes" to bytes,
                    "sizeLabel" to null,
                    "item" to number,
                )
            }

    private fun imageExtension(url: String): String {
        val ext = android.net.Uri.parse(url).lastPathSegment
            ?.substringAfterLast('.', "")
            ?.lowercase()
        return ext?.takeIf { it in IMAGE_EXTENSIONS } ?: "jpg"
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

    private fun mapError(error: YoutubeDLException, instagram: Boolean): MediaExtractException {
        val stderr = error.message.orEmpty()
        val message = stderr.lineSequence()
            .map(String::trim)
            .lastOrNull { it.startsWith("ERROR:") }
            ?.removePrefix("ERROR:")
            ?.trim()
            ?: stderr.trim().ifEmpty { "Falha desconhecida do yt-dlp." }
        val lower = stderr.lowercase()
        if (!instagram) {
            return MediaExtractException("EXTRACTION_FAILED", message)
        }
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
        val IMAGE_EXTENSIONS = setOf("jpg", "jpeg", "png", "webp", "heic")

        /** Above 1080p YouTube has only VP9/AV1, which many apps cannot play in MP4. */
        const val DEFAULT_RES = 1080
        const val MIN_RES = 144
        const val MAX_VIDEO_OPTIONS = 6

        /**
         * Without it a connection that stalls (for example while Android
         * suspends the network of a background app) blocks yt-dlp forever.
         */
        const val SOCKET_TIMEOUT_SECONDS = "30"

        /** Share of a video download's progress given to the video stream. */
        const val VIDEO_SHARE = 0.85
    }
}

class MediaExtractException(
    val code: String,
    message: String,
    val details: Any? = null,
) : Exception(message)
