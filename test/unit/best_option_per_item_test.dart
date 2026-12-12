import 'package:flutter_test/flutter_test.dart';
import 'package:video_downloader/models/media_option.dart';
import 'package:video_downloader/providers/app_provider.dart';

MediaOption _option(
  MediaType type,
  String quality, {
  String format = 'mp4',
  int? item,
  String? url,
}) => MediaOption(
  type: type,
  format: format,
  quality: quality,
  url: url ?? 'https://cdn.test/$quality-$item.$format',
  item: item,
);

void main() {
  group('AppProvider.bestOptionPerItem', () {
    test('mídia de um item só devolve a melhor opção', () {
      final best = AppProvider.bestOptionPerItem([
        _option(MediaType.video, '480p'),
        _option(MediaType.video, '1080p'),
        _option(MediaType.audio, 'Áudio', format: 'm4a'),
      ]);

      expect(best, hasLength(1));
      expect(best.single.quality, '1080p');
    });

    test('carrossel devolve a melhor opção de cada item, na ordem', () {
      final best = AppProvider.bestOptionPerItem([
        _option(MediaType.image, 'Foto 1 de 3', format: 'jpg', item: 1),
        _option(MediaType.video, 'Vídeo 2 de 3 • 1080p', item: 2),
        _option(MediaType.video, 'Vídeo 2 de 3 • 480p', item: 2),
        _option(MediaType.image, 'Foto 3 de 3', format: 'jpg', item: 3),
      ]);

      expect(best.map((o) => o.quality), [
        'Foto 1 de 3',
        'Vídeo 2 de 3 • 1080p',
        'Foto 3 de 3',
      ]);
    });

    test('ignora opções sem URL', () {
      final best = AppProvider.bestOptionPerItem([
        _option(MediaType.image, 'Foto 1 de 2', item: 1, url: ''),
        _option(MediaType.image, 'Foto 2 de 2', item: 2),
      ]);

      expect(best.map((o) => o.item), [2]);
    });

    test('usa o áudio quando não há vídeo nem foto', () {
      final best = AppProvider.bestOptionPerItem([
        _option(MediaType.audio, 'Áudio', format: 'm4a'),
      ]);

      expect(best.single.type, MediaType.audio);
    });
  });
}
