enum MediaType { video, audio, videoAudio, image }

class MediaOption {
  const MediaOption({
    required this.type,
    required this.format,
    required this.quality,
    required this.url,
    this.estimatedBytes,
    this.sizeLabel,
    this.item,
    this.ytDlpSelector,
  });

  final MediaType type;
  final String format;
  final String quality;
  final String url;
  final int? estimatedBytes;
  final String? sizeLabel;

  /// 1-based position of the item in a multi-item post (an Instagram
  /// carousel); null when the media has a single item.
  final int? item;

  /// When set, [url] is the page and the bundled yt-dlp downloads this
  /// quality (`video:<res>` or `audio`), merging video and audio if needed.
  final String? ytDlpSelector;

  String get label => '${quality.isNotEmpty ? quality : 'Padrão'} • $format';

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'format': format,
        'quality': quality,
        'url': url,
        'estimatedBytes': estimatedBytes,
        'sizeLabel': sizeLabel,
        'item': item,
        'ytDlpSelector': ytDlpSelector,
      };

  factory MediaOption.fromJson(Map<String, dynamic> json) {
    return MediaOption(
      type: MediaType.values.firstWhere(
        (element) => element.name == (json['type'] as String? ?? 'video'),
        orElse: () => MediaType.video,
      ),
      format: json['format'] as String? ?? 'mp4',
      quality: json['quality'] as String? ?? '720p',
      url: json['url'] as String? ?? '',
      estimatedBytes: (json['estimatedBytes'] as num?)?.toInt(),
      sizeLabel: json['sizeLabel'] as String?,
      item: (json['item'] as num?)?.toInt(),
      ytDlpSelector: json['ytDlpSelector'] as String?,
    );
  }
}
