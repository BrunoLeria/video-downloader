import 'dart:io';

import 'package:flutter/services.dart';
import 'package:video_downloader/extractors/generic_extractor.dart';
import 'package:video_downloader/extractors/media_extractor.dart';
import 'package:video_downloader/models/media_info.dart';
import 'package:video_downloader/models/media_option.dart';

/// Instagram refused the content without (or even with) a logged-in session.
class InstagramLoginRequiredException implements Exception {
  const InstagramLoginRequiredException(this.message, {this.loggedIn = false});

  final String message;

  /// Whether a session was already sent with the failed request.
  final bool loggedIn;

  @override
  String toString() => 'InstagramLoginRequiredException: $message';
}

/// On Android, extracts Instagram media with the yt-dlp copy bundled in the
/// app (see `YtDlpExtractor.kt`). Elsewhere it falls back to the backend.
class InstagramExtractor implements MediaExtractor {
  InstagramExtractor({required this.backendUrl})
    : _fallback = GenericExtractor(
        backendUrl: backendUrl,
        platform: SupportedPlatform.instagram,
      );

  final String backendUrl;
  final GenericExtractor _fallback;
  SupportedPlatform get platform => SupportedPlatform.instagram;
  static const _channel = MethodChannel('video_downloader/instagram');

  /// One yt-dlp run returns both the info and the formats, so the options are
  /// kept here between [fetchInfo] and [listOptions] instead of running twice.
  final Map<String, List<MediaOption>> _optionsByUrl = {};

  @override
  bool canHandle(Uri url) {
    final host = url.host.toLowerCase();
    return host == 'instagram.com' || host.endsWith('.instagram.com');
  }

  @override
  Future<MediaInfo> fetchInfo(Uri url) async {
    if (!Platform.isAndroid) {
      return _fallback.fetchInfo(url);
    }

    final map = await _extract(url);
    _optionsByUrl[url.toString()] = parseOptions(map['options']);
    return MediaInfo(
      platform: SupportedPlatform.instagram,
      title: map['title'] as String? ?? 'Mídia do Instagram',
      author: map['author'] as String? ?? 'Desconhecido',
      thumbnail: map['thumbnail'] as String? ?? '',
      duration: Duration(
        seconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
      ),
      originalUrl: url.toString(),
    );
  }

  @override
  Future<List<MediaOption>> listOptions(MediaInfo info) async {
    final url = Uri.tryParse(info.originalUrl);
    if (url == null) {
      return const [];
    }
    if (!Platform.isAndroid) {
      return _fallback.listOptions(info);
    }

    final cached = _optionsByUrl.remove(info.originalUrl);
    if (cached != null) {
      return cached;
    }
    final map = await _extract(url);
    return parseOptions(map['options']);
  }

  Future<Map<String, dynamic>> _extract(Uri url) async {
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('extract', {
        'url': url.toString(),
      });
      if (map == null) {
        throw const FormatException(
          'O extrator Android não retornou informações.',
        );
      }
      return map;
    } on PlatformException catch (error) {
      throw mapPlatformError(error);
    }
  }

  /// Turns an error from the Android extractor into the exception the app shows.
  static Exception mapPlatformError(PlatformException error) {
    if (error.code == 'LOGIN_REQUIRED') {
      final details = error.details;
      return InstagramLoginRequiredException(
        error.message ?? 'O Instagram exige login para este conteúdo.',
        loggedIn: details is Map && details['loggedIn'] == true,
      );
    }
    return FormatException(
      error.message?.isNotEmpty == true
          ? error.message!
          : 'Falha ao extrair o Instagram.',
    );
  }

  static List<MediaOption> parseOptions(Object? raw) {
    final list = raw is List ? raw : const [];
    return list
        .whereType<Map>()
        .map((item) {
          final option = Map<String, dynamic>.from(item);
          return MediaOption(
            type: option['type'] == 'image' ? MediaType.image : MediaType.video,
            format: option['format'] as String? ?? 'mp4',
            quality: option['quality'] as String? ?? 'Original',
            url: option['url'] as String? ?? '',
            estimatedBytes: (option['estimatedBytes'] as num?)?.toInt(),
            sizeLabel: option['sizeLabel'] as String?,
            item: (option['item'] as num?)?.toInt(),
          );
        })
        .where((option) => option.url.isNotEmpty)
        .toList();
  }
}
