enum ReaderColorMode { color, grayscale, invert, fourTone }

class ReaderColorTuning {
  const ReaderColorTuning({
    this.mode = ReaderColorMode.color,
    this.brightness = 0,
    this.contrast = 0,
    this.gamma = 1,
    this.saturation = 1,
    this.hue = 0,
  });

  static const brightnessRange = (min: -.5, max: .5);
  static const contrastRange = (min: -.5, max: 1.5);
  static const gammaRange = (min: .25, max: 4.0);
  static const saturationRange = (min: 0.0, max: 2.0);
  static const hueRange = (min: -180.0, max: 180.0);

  final ReaderColorMode mode;
  final double brightness;
  final double contrast;
  final double gamma;
  final double saturation;
  final double hue;

  bool get isOriginal => this == const ReaderColorTuning();

  ReaderColorTuning copyWith({
    ReaderColorMode? mode,
    double? brightness,
    double? contrast,
    double? gamma,
    double? saturation,
    double? hue,
  }) => ReaderColorTuning(
    mode: mode ?? this.mode,
    brightness: brightness ?? this.brightness,
    contrast: contrast ?? this.contrast,
    gamma: gamma ?? this.gamma,
    saturation: saturation ?? this.saturation,
    hue: hue ?? this.hue,
  );

  Map<String, Object> toJson() => {
    'mode': mode.name,
    'brightness': brightness,
    'contrast': contrast,
    'gamma': gamma,
    'saturation': saturation,
    'hue': hue,
  };

  static ReaderColorTuning fromJson(Object? json) {
    if (json is! Map) return const ReaderColorTuning();
    double number(
      String key,
      ({double min, double max}) range,
      double fallback,
    ) {
      final value = json[key];
      return value is num && value.isFinite
          ? value.toDouble().clamp(range.min, range.max)
          : fallback;
    }

    return ReaderColorTuning(
      mode: ReaderColorMode.values.firstWhere(
        (mode) => mode.name == json['mode'],
        orElse: () => ReaderColorMode.color,
      ),
      brightness: number('brightness', brightnessRange, 0),
      contrast: number('contrast', contrastRange, 0),
      gamma: number('gamma', gammaRange, 1),
      saturation: number('saturation', saturationRange, 1),
      hue: number('hue', hueRange, 0),
    );
  }

  Object get _values => (mode, brightness, contrast, gamma, saturation, hue);

  @override
  bool operator ==(Object other) =>
      other is ReaderColorTuning && _values == other._values;

  @override
  int get hashCode => _values.hashCode;
}
