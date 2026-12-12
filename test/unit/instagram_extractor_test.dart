import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_downloader/extractors/instagram_extractor.dart';
import 'package:video_downloader/models/media_info.dart';
import 'package:video_downloader/models/media_option.dart';

void main() {
  group('InstagramExtractor', () {
    final extractor = InstagramExtractor(backendUrl: 'https://backend.test/extract');

    test('aceita URLs do domínio e subdomínios do Instagram', () {
      expect(
        extractor.canHandle(Uri.parse('https://www.instagram.com/reel/abc123')),
        isTrue,
      );
      expect(
        extractor.canHandle(Uri.parse('https://instagram.com/p/abc123')),
        isTrue,
      );
    });

    test('não aceita domínios que apenas contenham instagram.com', () {
      expect(
        extractor.canHandle(Uri.parse('https://notinstagram.com/reel/abc123')),
        isFalse,
      );
    });

    test('identifica o resultado como Instagram', () {
      expect(extractor.platform, SupportedPlatform.instagram);
    });

    test('converte as opções do yt-dlp e descarta URLs vazias', () {
      final options = InstagramExtractor.parseOptions([
        {
          'format': 'mp4',
          'quality': '1080p',
          'url': 'https://scontent.cdninstagram.com/v/a.mp4',
          'estimatedBytes': 1234,
        },
        {'format': 'mp4', 'quality': '720p', 'url': ''},
        'invalid',
      ]);

      expect(options, hasLength(1));
      expect(options.single.quality, '1080p');
      expect(options.single.estimatedBytes, 1234);
    });

    test('retorna lista vazia quando não há opções', () {
      expect(InstagramExtractor.parseOptions(null), isEmpty);
    });
  
    test('LOGIN_REQUIRED sem sessão vira InstagramLoginRequiredException', () {
      final error = InstagramExtractor.mapPlatformError(
        PlatformException(
          code: 'LOGIN_REQUIRED',
          message: 'O Instagram não liberou este conteúdo sem login.',
          details: {'loggedIn': false},
        ),
      );
      expect(error, isA<InstagramLoginRequiredException>());
      expect((error as InstagramLoginRequiredException).loggedIn, isFalse);
    });

    test('LOGIN_REQUIRED com sessão marca loggedIn', () {
      final error = InstagramExtractor.mapPlatformError(
        PlatformException(code: 'LOGIN_REQUIRED', details: {'loggedIn': true}),
      );
      expect((error as InstagramLoginRequiredException).loggedIn, isTrue);
    });

    test('outros códigos continuam como FormatException', () {
      final error = InstagramExtractor.mapPlatformError(
        PlatformException(code: 'EXTRACTION_FAILED', message: 'falhou'),
      );
      expect(error, isA<FormatException>());
      expect((error as FormatException).message, 'falhou');
    });

    test('converte fotos do yt-dlp em opções de imagem com o item', () {
      final options = InstagramExtractor.parseOptions([
        {
          'type': 'image',
          'format': 'jpg',
          'quality': 'Foto 2 de 3',
          'url': 'https://scontent.cdninstagram.com/v/b.jpg',
          'item': 2,
        },
        {
          'type': 'video',
          'format': 'mp4',
          'quality': 'Vídeo 3 de 3 • 720p',
          'url': 'https://scontent.cdninstagram.com/v/c.mp4',
          'item': 3,
        },
      ]);

      expect(options.map((o) => o.type), [MediaType.image, MediaType.video]);
      expect(options.map((o) => o.item), [2, 3]);
      expect(options.first.format, 'jpg');
    });
});
}
