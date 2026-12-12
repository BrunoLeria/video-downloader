package com.example.video_downloader

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Bitmap
import android.os.Bundle
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient

/**
 * Shows Instagram's own login page in a WebView. The user types the password
 * into Instagram's page; the app never reads it. Once Instagram sets the
 * `sessionid` cookie, the cookies are saved for yt-dlp and the activity closes
 * with [Activity.RESULT_OK].
 */
class InstagramLoginActivity : Activity() {
    private lateinit var webView: WebView
    private var finished = false

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        title = "Entrar no Instagram"

        webView = WebView(this)
        setContentView(webView)

        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(webView, true)
        }
        webView.settings.apply {
            // Instagram's login page does not work without JavaScript and DOM storage.
            javaScriptEnabled = true
            domStorageEnabled = true
        }
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView,
                request: WebResourceRequest,
            ): Boolean = !isAllowed(request.url.scheme, request.url.host)

            override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
                finishIfLoggedIn()
            }

            override fun onPageFinished(view: WebView, url: String?) {
                finishIfLoggedIn()
            }

            // Instagram is a single-page app: after login it changes the URL
            // with history.pushState, which does not start a new page load.
            override fun doUpdateVisitedHistory(view: WebView, url: String?, isReload: Boolean) {
                finishIfLoggedIn()
            }
        }

        setResult(RESULT_CANCELED)
        if (savedInstanceState != null) {
            webView.restoreState(savedInstanceState)
        } else {
            webView.loadUrl(LOGIN_URL)
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        webView.saveState(outState)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (webView.canGoBack()) {
            webView.goBack()
        } else {
            @Suppress("DEPRECATION")
            super.onBackPressed()
        }
    }

    override fun onDestroy() {
        webView.destroy()
        super.onDestroy()
    }

    private fun finishIfLoggedIn() {
        if (finished || !InstagramSession.saveFromWebView(applicationContext)) {
            return
        }
        finished = true
        setResult(RESULT_OK)
        finish()
    }

    /** Keeps the WebView on Instagram and its Facebook login; anything else is blocked. */
    private fun isAllowed(scheme: String?, host: String?): Boolean {
        if (scheme != "https") return false
        val lower = host?.lowercase() ?: return false
        return ALLOWED_DOMAINS.any { lower == it || lower.endsWith(".$it") }
    }

    private companion object {
        const val LOGIN_URL = "https://www.instagram.com/accounts/login/"
        val ALLOWED_DOMAINS = listOf("instagram.com", "facebook.com", "fbcdn.net", "cdninstagram.com")
    }
}
