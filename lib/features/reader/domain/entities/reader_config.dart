import 'reader_color_tuning.dart';
import 'reader_gesture.dart';
import 'reader_keyboard.dart';

/// 阅读模式
enum ReaderMode {
  /// 单页（翻页浏览）
  single,

  /// 连续滚动（纵向长列表）
  continuous,

  /// 固定双页（横向跨页独占）
  doublePage,

  /// 按可用窗口尺寸切换单页 / 双页
  adaptive,
}

extension ReaderModeLabel on ReaderMode {
  String get label => switch (this) {
    ReaderMode.single => '单页',
    ReaderMode.continuous => '连续滚动',
    ReaderMode.doublePage => '双页',
    ReaderMode.adaptive => '自动双页',
  };
}

/// 阅读方向
enum ReadingDirection {
  /// 左 → 右（欧美漫画）
  ltr,

  /// 右 → 左（日本漫画）
  rtl,

  /// 上下
  vertical,
}

/// 页面缩放模式
enum PageFit {
  /// 适应屏幕（完整显示，可能留边）
  screen,

  /// 适应宽度
  width,

  /// 适应高度
  height,

  /// 原始尺寸
  original,

  /// 智能适配（竖图 fitWidth，横图 contain）
  smart,
}

/// 边距裁切设置（四边百分比 0.0 ~ 0.25）
class CropMargins {
  const CropMargins({
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  bool get isZero => left == 0 && top == 0 && right == 0 && bottom == 0;

  CropMargins copyWith({
    double? left,
    double? top,
    double? right,
    double? bottom,
  }) => CropMargins(
    left: left ?? this.left,
    top: top ?? this.top,
    right: right ?? this.right,
    bottom: bottom ?? this.bottom,
  );

  Map<String, dynamic> toJson() => {
    'l': left,
    't': top,
    'r': right,
    'b': bottom,
  };

  factory CropMargins.fromJson(Map<String, dynamic> json) => CropMargins(
    left: (json['l'] as num?)?.toDouble() ?? 0,
    top: (json['t'] as num?)?.toDouble() ?? 0,
    right: (json['r'] as num?)?.toDouble() ?? 0,
    bottom: (json['b'] as num?)?.toDouble() ?? 0,
  );
}

/// 阅读器配置（全局默认 + 漫画级覆盖两层）
class ReaderConfig {
  const ReaderConfig({
    this.mode = ReaderMode.single,
    this.direction = ReadingDirection.rtl,
    this.fit = PageFit.screen,
    this.coverAlone = true,
    this.splitWidePages = false,
    this.rotateQuarterTurns = 0,
    this.autoCrop = false,
    this.margins = const CropMargins(),
    this.colorTuning = const ReaderColorTuning(),
    this.shortcutZoomScale = defaultShortcutZoomScale,
    this.pageTurnAnimMs = 800,
    this.gestures = const GestureMapping(),
    this.keyboard = const ReaderKeyboardMapping(),
  });

  final ReaderMode mode;
  final ReadingDirection direction;
  final PageFit fit;

  /// 双页布局中封面是否独立显示
  final bool coverAlone;

  /// 有效单页布局将横向原图按阅读方向分为左右半页。
  final bool splitWidePages;

  /// 旋转（90° 步进：0 / 1 / 2 / 3）
  final int rotateQuarterTurns;

  /// 自动裁白边（采样算法，裁切框缓存于页面维度）
  final bool autoCrop;

  /// 手动边距裁切（四边百分比）
  final CropMargins margins;

  final ReaderColorTuning colorTuning;

  static const defaultShortcutZoomScale = 2.5;
  static const shortcutZoomScales = [1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0];

  /// Magnification relative to the fitted page for the toggle-zoom action.
  final double shortcutZoomScale;

  /// 左右点击翻页的过渡动画时长（毫秒；单页与连续滚动共用）
  final int pageTurnAnimMs;

  /// 手势映射
  final GestureMapping gestures;

  /// 桌面/外接键盘组合覆盖。
  final ReaderKeyboardMapping keyboard;

  ReaderConfig copyWith({
    ReaderMode? mode,
    ReadingDirection? direction,
    PageFit? fit,
    bool? coverAlone,
    bool? splitWidePages,
    int? rotateQuarterTurns,
    bool? autoCrop,
    CropMargins? margins,
    ReaderColorTuning? colorTuning,
    double? shortcutZoomScale,
    int? pageTurnAnimMs,
    GestureMapping? gestures,
    ReaderKeyboardMapping? keyboard,
  }) => ReaderConfig(
    mode: mode ?? this.mode,
    direction: direction ?? this.direction,
    fit: fit ?? this.fit,
    coverAlone: coverAlone ?? this.coverAlone,
    splitWidePages: splitWidePages ?? this.splitWidePages,
    rotateQuarterTurns: rotateQuarterTurns ?? this.rotateQuarterTurns,
    autoCrop: autoCrop ?? this.autoCrop,
    margins: margins ?? this.margins,
    colorTuning: colorTuning ?? this.colorTuning,
    shortcutZoomScale: shortcutZoomScale ?? this.shortcutZoomScale,
    pageTurnAnimMs: pageTurnAnimMs ?? this.pageTurnAnimMs,
    gestures: gestures ?? this.gestures,
    keyboard: keyboard ?? this.keyboard,
  );

  /// 是否为纵向滚动类模式
  bool get isVerticalScroll => mode == ReaderMode.continuous;

  bool get usesContinuousContentHeight =>
      isVerticalScroll &&
      rotateQuarterTurns == 0 &&
      (fit == PageFit.width || fit == PageFit.smart);

  /// 连续滚动适应宽度，其余模式适应屏幕
  static PageFit defaultFitFor(ReaderMode mode) => switch (mode) {
    ReaderMode.single ||
    ReaderMode.doublePage ||
    ReaderMode.adaptive => PageFit.screen,
    ReaderMode.continuous => PageFit.width,
  };

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'direction': direction.name,
    'fit': fit.name,
    'coverAlone': coverAlone,
    'splitWidePages': splitWidePages,
    'rotate': rotateQuarterTurns,
    'autoCrop': autoCrop,
    'margins': margins.toJson(),
    if (!colorTuning.isOriginal) 'colorTuning': colorTuning.toJson(),
    'shortcutZoomScale': shortcutZoomScale,
    'pageTurnAnimMs': pageTurnAnimMs,
    'gestures': gestures.toJson(),
    'keyboard': keyboard.toJson(),
  };

  factory ReaderConfig.fromJson(Map<String, dynamic> json) => ReaderConfig(
    mode: _modeFromName(json['mode']),
    direction: _e(
      ReadingDirection.values,
      json['direction'],
      ReadingDirection.rtl,
    ),
    fit: _e(PageFit.values, json['fit'], PageFit.screen),
    coverAlone: json['coverAlone'] as bool? ?? true,
    splitWidePages: json['splitWidePages'] as bool? ?? false,
    rotateQuarterTurns: (json['rotate'] as num?)?.toInt() ?? 0,
    autoCrop: json['autoCrop'] as bool? ?? false,
    margins: json['margins'] is Map
        ? CropMargins.fromJson(json['margins'] as Map<String, dynamic>)
        : const CropMargins(),
    colorTuning: ReaderColorTuning.fromJson(json['colorTuning']),
    shortcutZoomScale: _shortcutZoomScaleFromJson(json['shortcutZoomScale']),
    pageTurnAnimMs: (json['pageTurnAnimMs'] as num?)?.toInt() ?? 800,
    gestures: json['gestures'] is Map
        ? GestureMapping.fromJson(json['gestures'] as Map<String, dynamic>)
        : const GestureMapping(),
    keyboard: json['keyboard'] is Map
        ? ReaderKeyboardMapping.fromJson(
            json['keyboard'] as Map<String, dynamic>,
          )
        : const ReaderKeyboardMapping(),
  );

  static double _shortcutZoomScaleFromJson(Object? value) =>
      value is num && shortcutZoomScales.contains(value)
      ? value.toDouble()
      : defaultShortcutZoomScale;

  /// 保留旧双页配置；旧连续双页 / Webtoon 兼容为连续滚动
  static ReaderMode _modeFromName(Object? name) {
    return switch (name) {
      'continuous' => ReaderMode.continuous,
      'continuousDouble' || 'webtoon' => ReaderMode.continuous,
      'doublePage' => ReaderMode.doublePage,
      'adaptive' => ReaderMode.adaptive,
      'single' => ReaderMode.single,
      _ => ReaderMode.single,
    };
  }

  static T _e<T extends Enum>(List<T> values, Object? name, T fallback) {
    if (name is String) {
      for (final value in values) {
        if (value.name == name) return value;
      }
    }
    return fallback;
  }
}
