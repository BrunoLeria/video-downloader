package com.example.video_downloader

import android.content.Context
import android.webkit.CookieManager
import java.io.File

/**
 * Keeps the Instagram session the user created in [InstagramLoginActivity] as a
 * Netscape cookies.txt file, the format yt-dlp reads with `--cookies`.
 *
 * The file lives in the app's private storage and never leaves the device.
 */
object InstagramSession {
    private const val FILE_NAME = "instagram_cookies.txt"
    private const val INSTAGRAM_URL = "https://www.instagram.com"
    private const val SESSION_COOKIE = "sessionid"
    private const val ONE_YEAR_SECONDS = 365L * 24 * 60 * 60

    fun cookieFile(context: Context): File = File(context.filesDir, FILE_NAME)

    /** True when a saved cookies file holds an Instagram session. */
    fun isLoggedIn(context: Context): Boolean {
        val file = cookieFile(context)
        return file.isFile && file.readLines().any { line ->
            line.split('\t').getOrNull(5) == SESSION_COOKIE
        }
    }

    /** The WebView's Instagram cookies, or an empty map when there are none. */
    fun webViewCookies(): Map<String, String> {
        val header = CookieManager.getInstance().getCookie(INSTAGRAM_URL).orEmpty()
        return parseCookieHeader(header)
    }

    fun hasSession(cookies: Map<String, String>): Boolean =
        !cookies[SESSION_COOKIE].isNullOrBlank()

    /** Writes the WebView's Instagram cookies for yt-dlp. Returns false without a session. */
    fun saveFromWebView(context: Context): Boolean {
        val cookies = webViewCookies()
        if (!hasSession(cookies)) {
            return false
        }
        CookieManager.getInstance().flush()
        val expiry = System.currentTimeMillis() / 1000 + ONE_YEAR_SECONDS
        cookieFile(context).writeText(toNetscape(cookies, expiry))
        return true
    }

    fun logout(context: Context, onDone: () -> Unit) {
        cookieFile(context).delete()
        val manager = CookieManager.getInstance()
        manager.removeAllCookies {
            manager.flush()
            onDone()
        }
    }

    /** Parses a `Cookie:` header value ("a=1; b=2") into name/value pairs. */
    fun parseCookieHeader(header: String): Map<String, String> =
        header.split(';')
            .mapNotNull { part ->
                val index = part.indexOf('=')
                if (index <= 0) return@mapNotNull null
                val name = part.substring(0, index).trim()
                val value = part.substring(index + 1).trim()
                if (name.isEmpty()) null else name to value
            }
            .toMap()

    fun toNetscape(cookies: Map<String, String>, expirySeconds: Long): String =
        buildString {
            append("# Netscape HTTP Cookie File\n")
            cookies.forEach { (name, value) ->
                // domain, include subdomains, path, secure, expiry, name, value
                append(".instagram.com\tTRUE\t/\tTRUE\t$expirySeconds\t$name\t$value\n")
            }
        }
}
