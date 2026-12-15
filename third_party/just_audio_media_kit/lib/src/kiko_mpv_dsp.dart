/// Builds an mpv `af` filter chain from KikoFlu's AudioEffectSettings JSON.
///
/// Returns an empty string when effects are disabled or no processing is
/// needed. The returned value is suitable for libmpv's `af` property.
String buildKikoMpvAudioFilter(Map<String, dynamic> config) {
  if (config['enabled'] != true) return '';

  String fmt(num value) {
    final text = value.toDouble().toStringAsFixed(3);
    return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  double bounded(Object? value, double fallback, double min, double max) {
    final n = value is num ? value.toDouble() : fallback;
    return (n.isFinite ? n : fallback).clamp(min, max).toDouble();
  }

  final graph = <String>[];
  final bands = config['bands'];
  if (bands is List) {
    for (final raw in bands) {
      if (raw is! Map) continue;
      final band = Map<String, dynamic>.from(raw);
      final gain = bounded(band['gain'], 0, -12, 12);
      if (gain.abs() < 0.001) continue;
      final frequency = bounded(band['frequency'], 1000, 20, 20000);
      final q = bounded(band['q'], 1.5, 0.2, 10);
      final type = (band['type'] is num)
          ? (band['type'] as num).toInt().clamp(0, 2)
          : 0;
      final filter = type == 1
          ? 'bass'
          : type == 2
              ? 'treble'
              : 'equalizer';
      graph.add(
        '$filter=f=${fmt(frequency)}:t=q:w=${fmt(q)}:g=${fmt(gain)}',
      );
    }
  }

  final preamp = bounded(config['preamp'], 0, -12, 12);
  if (preamp.abs() >= 0.001) {
    graph.add('volume=${fmt(preamp)}dB');
  }

  final width = bounded(config['width'], 1, 0, 2);
  if ((width - 1).abs() >= 0.001) {
    graph.add('extrastereo=m=${fmt(width)}');
  }

  if (graph.isEmpty) return '';
  // Safety limiter near -1 dBFS to prevent clipping from preamp/boost.
  graph.add('alimiter=limit=0.891:level=disabled');
  return 'lavfi=[${graph.join(',')}]';
}
