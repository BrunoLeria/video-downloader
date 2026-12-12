import 'dart:io';

import 'package:flutter/services.dart';

/// The Instagram session used by the in-app yt-dlp on Android.
///
/// Login happens in Instagram's own page inside a native WebView
/// (`InstagramLoginActivity.kt`); the app only keeps the resulting cookies.
class InstagramSessionService {
  const InstagramSessionService();

  static const _channel = MethodChannel('video_downloader/instagram');

  /// Login is only needed (and only available) where yt-dlp runs in the app.
  bool get isSupported => Platform.isAndroid;

  Future<bool> isLoggedIn() async {
    if (!isSupported) return false;
    return await _channel.invokeMethod<bool>('isLoggedIn') ?? false;
  }

  /// Opens the login page. Returns true when a session was saved.
  Future<bool> login() async {
    if (!isSupported) return false;
    return await _channel.invokeMethod<bool>('login') ?? false;
  }

  Future<void> logout() async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('logout');
  }
}
