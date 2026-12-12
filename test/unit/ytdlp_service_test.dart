import 'package:flutter_test/flutter_test.dart';
import 'package:video_downloader/models/media_option.dart';
import 'package:video_downloader/services/ytdlp_service.dart';

void main() {
  group('YtDlpService.parseOptions', () {
    const page = 'https://www.youtube.com/watch?v=8eixmIzR3Z8';

    test('converte qualidades de vídeo e o áudio com o seletor do yt-dlp', () {
      final options = YtDlpService.parseOptions([
        {
          'type': 'video',
          'format': 'mp4',
          'quality': '1080p',
          'url': page,
          'estimatedBytes': 17927331,
          'ytDlpSelector': 'video:1080',
        },
        {
          'type': 'audio',
          'format': 'm4a',
          'quality': 'Áudio',
          'url': page,
          'ytDlpSelector': 'audio',
        },
      ]);

      expect(options.map((o) => o.type), [MediaType.video, MediaType.audio]);
      expect(options.map((o) => o.ytDlpSelector), ['video:1080', 'audio']);
      expect(options.first.url, page);
      expect(options.first.sizeLabel, startsWith('~'));
      expect(options.last.sizeLabel, isNull);
    });

    test('descarta opções sem URL ou sem seletor', () {
      final options = YtDlpService.parseOptions([
        {'type': 'video', 'url': '', 'ytDlpSelector': 'video:720'},
        {'type': 'video', 'url': page},
        'invalid',
      ]);

      expect(options, isEmpty);
    });
  });

  test('MediaOption preserva o seletor do yt-dlp no JSON', () {
    const option = MediaOption(
      type: MediaType.video,
      format: 'mp4',
      quality: '720p',
      url: 'https://www.youtube.com/watch?v=abc',
      ytDlpSelector: 'video:720',
    );

    expect(MediaOption.fromJson(option.toJson()).ytDlpSelector, 'video:720');
  });
}
