import 'dart:io';

import 'package:dio/dio.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_downloader/extractors/generic_extractor.dart';
import 'package:video_downloader/extractors/instagram_extractor.dart';
import 'package:video_downloader/extractors/media_extractor.dart';
import 'package:video_downloader/extractors/youtube_extractor.dart';
import 'package:video_downloader/models/app_settings.dart';
import 'package:video_downloader/models/download_history.dart';
import 'package:video_downloader/models/download_task.dart';
import 'package:video_downloader/models/debug_report.dart';
import 'package:video_downloader/models/media_info.dart';
import 'package:video_downloader/models/media_option.dart';
import 'package:video_downloader/services/app_database.dart';
import 'package:video_downloader/services/download_service.dart';
import 'package:video_downloader/services/instagram_session_service.dart';
import 'package:video_downloader/services/notification_service.dart';
import 'package:video_downloader/services/permission_service.dart';
import 'package:video_downloader/services/platform_detector.dart';
import 'package:video_downloader/services/settings_service.dart';
import 'package:video_downloader/services/url_normalizer.dart';
import 'package:video_downloader/services/ytdlp_service.dart';

class AppProvider extends ChangeNotifier {
  AppProvider() {
    _settingsService = SettingsService();
  }

  late final SettingsService _settingsService;
  final AppDatabase _database = AppDatabase.instance;
  final List<MediaExtractor> _extractors = [];
  final InstagramSessionService _instagramSession =
      const InstagramSessionService();

  AppSettings _settings = const AppSettings();
  bool _isLoading = false;
  bool _needsTerms = true;
  String? _errorMessage;
  String? _debugErrorDetails;
  MediaInfo? _currentMedia;
  List<MediaOption> _currentOptions = const [];
  List<DownloadTask> _downloads = const [];
  List<DownloadHistoryItem> _history = const [];
  List<DebugReport> _debugReports = const [];
  bool _instagramLoggedIn = false;
  bool _needsInstagramLogin = false;
  String? _lastAttemptedUrl;

  AppSettings get settings => _settings;
  bool get isLoading => _isLoading;
  bool get needsTerms => _needsTerms;
  String? get errorMessage => _errorMessage;
  String? get debugErrorDetails => _debugErrorDetails;
  MediaInfo? get currentMedia => _currentMedia;
  List<MediaOption> get currentOptions => _currentOptions;
  List<DownloadTask> get downloads => _downloads;
  List<DownloadHistoryItem> get history => _history;
  List<DebugReport> get debugReports => _debugReports;
  bool get instagramLoginSupported => _instagramSession.isSupported;
  bool get instagramLoggedIn => _instagramLoggedIn;

  /// The last fetch failed because Instagram wants a logged-in session.
  bool get needsInstagramLogin => _needsInstagramLogin;

  MediaOption? get quickDownloadOption {
    final options = quickDownloadOptions;
    return options.isEmpty ? null : options.first;
  }

  /// What the quick share sends: the best option of every item of a
  /// multi-item post (an Instagram carousel), or the single best option.
  List<MediaOption> get quickDownloadOptions =>
      bestOptionPerItem(_currentOptions);

  String get quickShareLabel {
    final options = quickDownloadOptions;
    if (options.length > 1) {
      return 'Compartilhamento rápido (${options.length} itens)';
    }
    if (options.isNotEmpty && options.first.type == MediaType.image) {
      return 'Compartilhamento rápido (foto)';
    }
    return 'Compartilhamento rápido (MP4)';
  }

  /// The best option of each item, in item order. Options without an item
  /// index form a single group, so single-item media yields one option.
  static List<MediaOption> bestOptionPerItem(List<MediaOption> options) {
    final groups = <int?, List<MediaOption>>{};
    for (final option in options) {
      if (option.url.trim().isEmpty) {
        continue;
      }
      groups.putIfAbsent(option.item, () => []).add(option);
    }
    return [
      for (final group in groups.values) _bestOption(group),
    ];
  }

  /// Prefers video or photo over audio, then MP4, then the highest quality.
  static MediaOption _bestOption(List<MediaOption> options) {
    final candidates = options.where(
      (option) => option.type != MediaType.audio,
    );
    if (candidates.isEmpty) {
      return options.first;
    }
    return candidates.reduce(
      (best, option) => _optionScore(option) > _optionScore(best) ? option : best,
    );
  }

  static int _optionScore(MediaOption option) {
    final quality =
        int.tryParse(
          RegExp(r'(\d{3,4})p')
                  .firstMatch(option.quality.toLowerCase())
                  ?.group(1) ??
              '',
        ) ??
        0;
    final format = option.format.toLowerCase();
    final mp4Score = format == 'mp4' ? 1000000 : 0;
    return mp4Score +
        quality * 1000 +
        (option.estimatedBytes ?? 0).clamp(0, 999);
  }

  Future<void> initialize() async {
    _settings = await _settingsService.load();
    _needsTerms = !_settings.acceptedTerms;
    _extractors.addAll([
      YoutubeExtractor(),
      InstagramExtractor(backendUrl: _settings.backendUrl),
      GenericExtractor(backendUrl: _settings.backendUrl),
    ]);
    await _database.initialize();
    _history = await _database.fetchDownloads();
    _debugReports = await _database.fetchDebugReports();
    await NotificationService.initialize();
    await _refreshInstagramSession();
    notifyListeners();
  }

  Future<void> _refreshInstagramSession() async {
    try {
      _instagramLoggedIn = await _instagramSession.isLoggedIn();
    } catch (error) {
      debugPrint('Não foi possível ler a sessão do Instagram: $error');
      _instagramLoggedIn = false;
    }
  }

  /// Opens Instagram's login page. Returns true when a session was saved.
  Future<bool> loginInstagram() async {
    final ok = await _instagramSession.login();
    await _refreshInstagramSession();
    notifyListeners();
    return ok;
  }

  Future<void> logoutInstagram() async {
    await _instagramSession.logout();
    await _refreshInstagramSession();
    notifyListeners();
  }

  /// Logs in and, when it works, fetches the link that asked for login again.
  Future<bool> loginInstagramAndRetry() async {
    // A session Instagram rejected is replaced, not reused: the login page
    // would otherwise close at once on the old sessionid cookie.
    if (_instagramLoggedIn) {
      await _instagramSession.logout();
    }
    final ok = await loginInstagram();
    final url = _lastAttemptedUrl;
    if (ok && url != null) {
      await fetchMedia(url);
    }
    return ok;
  }

  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
    await _settingsService.save(settings);
    _extractors.clear();
    _extractors.addAll([
      YoutubeExtractor(),
      InstagramExtractor(backendUrl: settings.backendUrl),
      GenericExtractor(backendUrl: settings.backendUrl),
    ]);
    notifyListeners();
  }

  void acceptTerms() {
    _needsTerms = false;
    final updated = _settings.copyWith(acceptedTerms: true);
    saveSettings(updated);
  }

  MediaExtractor? _resolveExtractor(Uri url) {
    for (final extractor in _extractors) {
      if (extractor.canHandle(url)) {
        return extractor;
      }
    }
    return null;
  }

  Future<void> fetchMedia(String rawUrl) async {
    _errorMessage = null;
    _debugErrorDetails = null;
    _needsInstagramLogin = false;
    _lastAttemptedUrl = rawUrl;
    if (rawUrl.trim().isEmpty) {
      _errorMessage = 'Cole um link antes de buscar.';
      notifyListeners();
      return;
    }

    try {
      final normalized = UrlNormalizer.normalize(rawUrl);
      final uri = Uri.parse(normalized);
      final detector = PlatformDetector.detect(normalized);
      if (detector == SupportedPlatform.unsupported) {
        _errorMessage = 'Plataforma não suportada.';
        notifyListeners();
        return;
      }

      // On Android, Instagram is extracted in-app by the bundled yt-dlp, so
      // only links that actually go through the backend need a public one.
      final usesBackend =
          detector == SupportedPlatform.generic ||
          (detector == SupportedPlatform.instagram && !Platform.isAndroid);
      if (kReleaseMode && usesBackend) {
        final backend = Uri.tryParse(_settings.backendUrl);
        final isLocalBackend =
            backend != null &&
            (backend.host == '127.0.0.1' || backend.host == 'localhost');
        if (_settings.backendUrl.trim().isEmpty || isLocalBackend) {
          _errorMessage =
              'Configure um backend de extração público nas Configurações. '
              'localhost só funciona durante o modo de desenvolvimento.';
          notifyListeners();
          return;
        }
      }

      final extractor = _resolveExtractor(uri);
      if (extractor == null) {
        _errorMessage = 'Não foi possível reconhecer o link. Tente outro URL.';
        notifyListeners();
        return;
      }

      _isLoading = true;
      notifyListeners();

      final info = await extractor.fetchInfo(uri);
      final options = await extractor.listOptions(info);
      if (options.isEmpty) {
        await _recordDebugReport(
          originalUrl: rawUrl,
          normalizedUrl: normalized,
          platform: detector.name,
          errorMessage: 'Mídia indisponível ou privada.',
          stackTrace: '',
        );
        _errorMessage = 'Mídia indisponível ou privada.';
        _currentMedia = null;
        _currentOptions = const [];
        notifyListeners();
        return;
      }

      _currentMedia = info;
      _currentOptions = options;
      _settings = _settings.copyWith(lastUrl: normalized);
      await _settingsService.save(_settings);
      _errorMessage = null;
    } catch (error, stackTrace) {
      final message = error.toString();
      _debugErrorDetails = kDebugMode ? '$message\n$stackTrace' : null;
      debugPrint('Erro ao buscar mídia: $message');
      debugPrintStack(stackTrace: stackTrace);
      var userMessage =
          'Não foi possível carregar a mídia. Verifique o link e tente novamente.';
      if (error is InstagramLoginRequiredException) {
        _needsInstagramLogin = true;
        _errorMessage = error.loggedIn
            ? 'O Instagram recusou o acesso mesmo com sua conta conectada. '
                  'Verifique se você consegue ver o post no Instagram ou '
                  'entre novamente.'
            : 'O Instagram exige login para liberar este conteúdo. '
                  'Entre com sua conta para baixar.';
        _currentMedia = null;
        _currentOptions = const [];
        // Without a session this is expected, not a bug worth reporting.
        if (!error.loggedIn) {
          return;
        }
        userMessage = _errorMessage!;
      }
      if (error is DioException) {
        switch (error.type) {
          case DioExceptionType.connectionError:
          case DioExceptionType.connectionTimeout:
            userMessage =
                'Backend indisponível. Configure uma URL de extração acessível '
                'nas Configurações.';
            break;
          case DioExceptionType.receiveTimeout:
            userMessage = 'A extração demorou demais. Tente novamente ou use outro backend.';
            break;
          case DioExceptionType.badResponse:
            userMessage = 'O backend rejeitou a solicitação. Verifique a URL configurada.';
            break;
          default:
            break;
        }
      }
      await _recordDebugReport(
        originalUrl: rawUrl,
        normalizedUrl: (() {
          try {
            return UrlNormalizer.normalize(rawUrl);
          } catch (_) {
            return rawUrl.trim();
          }
        })(),
        platform: PlatformDetector.detect(rawUrl).name,
        errorMessage: message,
        stackTrace: stackTrace.toString(),
      );
      _errorMessage = userMessage;
      _currentMedia = null;
      _currentOptions = const [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> downloadMedia(
    MediaInfo info,
    MediaOption option, {
    bool quickShare = false,
  }) async {
    final temporary = quickShare && _settings.autoDeleteQuickShare;
    final saved = await _downloadToFile(info, option, temporary: temporary);
    if (saved == null) {
      return false;
    }
    if (quickShare) {
      await _shareAndCleanUp([saved], temporary: temporary);
    } else {
      await OpenFilex.open(saved.path);
    }
    notifyListeners();
    return true;
  }

  /// Downloads every option in turn, without opening the files.
  /// Returns how many were saved.
  Future<int> downloadAll(MediaInfo info, List<MediaOption> options) async {
    var saved = 0;
    for (final option in options) {
      if (await _downloadToFile(info, option, temporary: false) != null) {
        saved++;
      }
    }
    notifyListeners();
    return saved;
  }

  /// Downloads [option] and records it. A [temporary] file (quick share with
  /// auto-delete) is kept out of the history. Returns null on failure.
  Future<({String taskId, String path})?> _downloadToFile(
    MediaInfo info,
    MediaOption option, {
    required bool temporary,
  }) async {
    final safeName = _safeName(
      '${info.title}_${option.quality}_${option.format}',
      // yt-dlp options name their real container (mp4 or m4a); direct
      // downloads keep the .mp4 they always used, except photos.
      extension: option.type == MediaType.image || option.ytDlpSelector != null
          ? option.format
          : 'mp4',
    );
    final task = DownloadTask(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: info.title,
      platform: info.platform.name,
      optionLabel: option.label,
      fileName: safeName,
      status: 'downloading',
      progress: 0,
      cancelToken: CancelToken(),
    );

    final downloads = [..._downloads];
    downloads.insert(0, task);
    _downloads = downloads;
    notifyListeners();

    try {
      if (option.url.trim().isEmpty) {
        throw const FormatException(
          'A opção selecionada não possui URL de download.',
        );
      }

      final hasPermission =
          await PermissionService.requestDownloadPermissions();
      if (!hasPermission) {
        throw const FileSystemException('Permissão de armazenamento negada.');
      }

      final directory = await PermissionService.ensureDirectory(
        _settings.downloadDirectory,
      );
      final savePath = '${directory.path}/$safeName';
      await NotificationService.showProgressNotification(
        title: info.title,
        progress: 0,
      );
      void onProgress(int received, int total) {
        final progress = total > 0 ? (received / total) : 0.0;
        final updated = task.copyWith(
          progress: progress,
          bytesReceived: received,
          totalBytes: total,
          status: 'downloading',
        );
        final list = [..._downloads];
        final index = list.indexWhere((item) => item.id == task.id);
        if (index >= 0) {
          list[index] = updated;
          _downloads = list;
          notifyListeners();
        }
        NotificationService.showProgressNotification(
          title: info.title,
          progress: (progress * 100).round(),
        );
      }

      final String filePath;
      if (option.ytDlpSelector != null) {
        // yt-dlp reports a fraction; show it against the estimated size.
        final total = option.estimatedBytes ?? 0;
        filePath = await YtDlpService.download(
          option: option,
          savePath: savePath,
          id: task.id,
          cancelToken: task.cancelToken,
          onProgress: (fraction) => total > 0
              ? onProgress((fraction * total).round(), total)
              : onProgress((fraction * 1000).round(), 1000),
        );
      } else {
        filePath = await DownloadService.downloadFile(
          url: option.url,
          savePath: savePath,
          cancelToken: task.cancelToken,
          onProgress: onProgress,
        );
      }

      final completion = task.copyWith(
        status: 'completed',
        progress: 1,
        filePath: filePath,
      );
      final list = [..._downloads];
      final index = list.indexWhere((item) => item.id == task.id);
      if (index >= 0) {
        list[index] = completion;
        _downloads = list;
      }

      final file = File(filePath);
      final stat = await file.stat();
      if (!temporary) {
        final entry = DownloadHistoryItem(
          id: null,
          title: info.title,
          platform: info.platform.name,
          savedAt: DateTime.now(),
          fileSizeBytes: stat.size,
          status: 'completed',
          filePath: filePath,
          url: option.url,
        );
        await _database.insertDownload(entry);
        _history = await _database.fetchDownloads();
      }
      await NotificationService.showBasicNotification(
        title: 'Download finalizado',
        body: 'Arquivo salvo em ${directory.path}',
      );
      notifyListeners();
      return (taskId: task.id, path: filePath);
    } catch (error, stackTrace) {
      final message = error.toString();
      _debugErrorDetails = kDebugMode ? '$message\n$stackTrace' : null;
      debugPrint('Erro no download: $message');
      debugPrintStack(stackTrace: stackTrace);
      final list = [..._downloads];
      final index = list.indexWhere((item) => item.id == task.id);
      if (index >= 0) {
        list[index] = list[index].copyWith(
          status: 'failed',
          errorMessage: message,
        );
        _downloads = list;
      }
      _errorMessage = 'Não foi possível concluir o download.';
      try {
        await NotificationService.showBasicNotification(
          title: 'Download falhou',
          body: 'Verifique sua conexão e o espaço disponível.',
        );
      } catch (notificationError, notificationStackTrace) {
        debugPrint('Erro ao mostrar notificação de falha: $notificationError');
        debugPrintStack(stackTrace: notificationStackTrace);
      }
      notifyListeners();
      return null;
    }
  }

  /// Opens the share sheet with all [files] at once, then deletes them when
  /// they were only downloaded to be shared.
  Future<void> _shareAndCleanUp(
    List<({String taskId, String path})> files, {
    required bool temporary,
  }) async {
    await SharePlus.instance.share(
      ShareParams(files: [for (final file in files) XFile(file.path)]),
    );
    if (!temporary) {
      return;
    }
    final list = [..._downloads];
    for (final file in files) {
      await File(file.path).delete();
      final index = list.indexWhere((item) => item.id == file.taskId);
      if (index >= 0) {
        list[index] = list[index].copyWith(filePath: '');
      }
    }
    _downloads = list;
  }

  Future<bool> quickDownload() async {
    final media = _currentMedia;
    final options = quickDownloadOptions;
    if (media == null || options.isEmpty) {
      _errorMessage = 'Nenhuma opção de download está disponível.';
      notifyListeners();
      return false;
    }
    if (options.length == 1) {
      return downloadMedia(media, options.first, quickShare: true);
    }
    final temporary = _settings.autoDeleteQuickShare;
    final saved = <({String taskId, String path})>[];
    for (final option in options) {
      final file = await _downloadToFile(media, option, temporary: temporary);
      if (file != null) {
        saved.add(file);
      }
    }
    if (saved.isEmpty) {
      return false;
    }
    await _shareAndCleanUp(saved, temporary: temporary);
    notifyListeners();
    return true;
  }

  Future<void> cancelDownload(String taskId) async {
    final list = [..._downloads];
    final task = list.firstWhere(
      (item) => item.id == taskId,
      orElse: () => DownloadTask(
        id: '',
        title: '',
        platform: '',
        optionLabel: '',
        fileName: '',
      ),
    );
    if (task.id.isEmpty) {
      return;
    }
    task.cancelToken?.cancel();
    final updated = task.copyWith(status: 'cancelled');
    final index = list.indexWhere((item) => item.id == taskId);
    list[index] = updated;
    _downloads = list;
    notifyListeners();
  }

  Future<void> refreshHistory() async {
    _history = await _database.fetchDownloads();
    notifyListeners();
  }

  Future<void> deleteHistoryItem(int id) async {
    await _database.deleteDownload(id);
    _history = await _database.fetchDownloads();
    notifyListeners();
  }

  Future<void> refreshDebugReports() async {
    _debugReports = await _database.fetchDebugReports();
    notifyListeners();
  }

  Future<void> deleteDebugReport(int id) async {
    await _database.deleteDebugReport(id);
    _debugReports = await _database.fetchDebugReports();
    notifyListeners();
  }

  Future<void> shareDebugReport(DebugReport report) async {
    await SharePlus.instance.share(
      ShareParams(
        text: report.toPrettyJson(),
        subject: 'Video Downloader debug report',
      ),
    );
  }

  Future<bool> openDebugReportIssue(DebugReport report) async {
    final body = report.toPrettyJson();
    final uri = Uri.https(
      'github.com',
      '/BrunoLeria/video-downloader/issues/new',
      {
        'title':
            '${_platformLabel(report.platform)} extraction failed: ${report.originalUrl.length > 80 ? '${report.originalUrl.substring(0, 80)}...' : report.originalUrl}',
        'body': '```json\n$body\n```',
        'labels': 'bug,debug-report',
      },
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static String _platformLabel(String platform) {
    if (platform.isEmpty) {
      return 'Media';
    }
    return '${platform[0].toUpperCase()}${platform.substring(1)}';
  }

  Future<void> _recordDebugReport({
    required String originalUrl,
    required String normalizedUrl,
    required String platform,
    required String errorMessage,
    required String stackTrace,
  }) async {
    final device = await _readDeviceDetails();
    final report = DebugReport(
      id: null,
      createdAt: DateTime.now(),
      originalUrl: originalUrl,
      normalizedUrl: normalizedUrl,
      platform: platform,
      backendUrl: _settings.backendUrl,
      errorMessage: errorMessage,
      stackTrace: stackTrace,
      appVersion: '1.0.0+1',
      device: device,
    );
    await _database.insertDebugReport(report);
    _debugReports = await _database.fetchDebugReports();
  }

  Future<Map<String, dynamic>> _readDeviceDetails() async {
    final deviceInfo = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final info = await deviceInfo.androidInfo;
      return {
        'platform': 'android',
        'manufacturer': info.manufacturer,
        'model': info.model,
        'androidVersion': info.version.release,
        'sdkInt': info.version.sdkInt,
        'device': info.device,
      };
    }
    if (Platform.isIOS) {
      final info = await deviceInfo.iosInfo;
      return {
        'platform': 'ios',
        'model': info.model,
        'name': info.name,
        'systemName': info.systemName,
        'systemVersion': info.systemVersion,
      };
    }
    return {'platform': Platform.operatingSystem};
  }

  String _safeName(String input, {String extension = 'mp4'}) {
    const accents = {
      'á': 'a',
      'à': 'a',
      'â': 'a',
      'ã': 'a',
      'ä': 'a',
      'é': 'e',
      'ê': 'e',
      'è': 'e',
      'ë': 'e',
      'í': 'i',
      'î': 'i',
      'ì': 'i',
      'ï': 'i',
      'ó': 'o',
      'ô': 'o',
      'õ': 'o',
      'ò': 'o',
      'ö': 'o',
      'ú': 'u',
      'û': 'u',
      'ù': 'u',
      'ü': 'u',
      'ç': 'c',
      'ñ': 'n',
    };
    final folded = input.split('').map((char) {
      final lower = char.toLowerCase();
      final plain = accents[lower];
      if (plain == null) return char;
      return char == lower ? plain : plain.toUpperCase();
    }).join();
    final safe = folded
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\-\s]'), '')
        .replaceAll(RegExp(r'\s+'), '_');
    return '${safe.isEmpty ? 'download' : safe}.$extension';
  }
}
