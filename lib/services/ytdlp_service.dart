import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:video_downloader/models/media_option.dart';
import 'package:video_downloader/services/download_service.dart';

/// The yt-dlp bundled in the Android app (`YtDlpExtractor.kt`), used for
/// YouTube: it lists the qualities and downloads one, merging the separate
/// video and audio streams with ffmpeg.
class YtDlpService {
  YtDlpService._();

  static const _channel = MethodChannel('video_downloader/ytdlp');
  static final Map<String, void Function(double)> _progressListeners = {};
  static bool _handlerSet = false;

  static Future<Map<String, dynamic>> extract(Uri url) async {
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('extract', {
        'url': url.toString(),
      });
      if (map == null) {
        throw const FormatException('O yt-dlp não retornou informações.');
      }
      return map;
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? 'Falha ao extrair com o yt-dlp.');
    }
  }

  /// Downloads [option] to [savePath]. [onProgress] gets 0 to 1. Cancelling
  /// [cancelToken] stops yt-dlp and throws a [DioException] of type cancel,
  /// like a regular download.
  static Future<String> download({
    required MediaOption option,
    required String savePath,
    required String id,
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    _ensureHandler();
    _progressListeners[id] = onProgress;
    unawaited(
      cancelToken?.whenCancel.then(
        (_) => _channel.invokeMethod<bool>('cancel', {'id': id}),
      ),
    );
    try {
      final path = await _channel.invokeMethod<String>('download', {
        'url': option.url,
        'selector': option.ytDlpSelector,
        'outputPath': savePath,
        'id': id,
      });
      return path ?? savePath;
    } on PlatformException catch (error) {
      if (error.code == 'CANCELLED') {
        throw DioException(
          requestOptions: RequestOptions(path: option.url),
          type: DioExceptionType.cancel,
          message: error.message,
        );
      }
      throw FormatException(error.message ?? 'Falha no download com o yt-dlp.');
    } finally {
      _progressListeners.remove(id);
    }
  }

  static void _ensureHandler() {
    if (_handlerSet) return;
    _handlerSet = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'progress') return;
      final args = Map<String, dynamic>.from(call.arguments as Map);
      final listener = _progressListeners[args['id']];
      final progress = (args['progress'] as num?)?.toDouble();
      if (listener != null && progress != null) {
        listener(progress.clamp(0, 1).toDouble());
      }
    });
  }

  /// Turns the options of an `extract` payload into [MediaOption]s.
  static List<MediaOption> parseOptions(Object? raw) {
    final list = raw is List ? raw : const [];
    return list
        .whereType<Map>()
        .map((item) {
          final option = Map<String, dynamic>.from(item);
          final bytes = (option['estimatedBytes'] as num?)?.toInt();
          return MediaOption(
            type: option['type'] == 'audio' ? MediaType.audio : MediaType.video,
            format: option['format'] as String? ?? 'mp4',
            quality: option['quality'] as String? ?? 'Original',
            url: option['url'] as String? ?? '',
            estimatedBytes: bytes,
            sizeLabel:
                option['sizeLabel'] as String? ??
                (bytes != null && bytes > 0
                    ? '~${DownloadService.formatSize(bytes)}'
                    : null),
            ytDlpSelector: option['ytDlpSelector'] as String?,
          );
        })
        .where(
          (option) =>
              option.url.isNotEmpty && (option.ytDlpSelector ?? '').isNotEmpty,
        )
        .toList();
  }
}
