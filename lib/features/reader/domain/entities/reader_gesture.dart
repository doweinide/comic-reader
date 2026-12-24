/// 阅读器动作（手势 / 快捷键的统一执行目标）
enum ReaderAction {
  nextPage,
  previousPage,
  nextChapter,
  previousChapter,
  toggleMenu,
  toggleZoom,
  favoritePage,
  none;

  /// 仅点按区域与默认左右键跟随阅读方向，自定义快捷键保持原动作。
  ReaderAction forDirection({required bool isRtl}) => !isRtl
      ? this
      : switch (this) {
          ReaderAction.nextPage => ReaderAction.previousPage,
          ReaderAction.previousPage => ReaderAction.nextPage,
          _ => this,
        };
}

enum TapZone {
  left,
  center,
  right,
  topLeft,
  topCenter,
  topRight,
  bottomLeft,
  bottomCenter,
  bottomRight,
}

enum TapZoneLayout { three, six }

/// 点击区域在整个阅读视口归一化计算，列/行分界可调整。
class GestureMapping {
  const GestureMapping({
    this.tapLeft = ReaderAction.previousPage,
    this.tapCenter = ReaderAction.toggleMenu,
    this.tapRight = ReaderAction.nextPage,
    this.tapTopLeft = ReaderAction.previousPage,
    this.tapTopCenter = ReaderAction.toggleMenu,
    this.tapTopRight = ReaderAction.nextPage,
    this.tapBottomLeft = ReaderAction.previousPage,
    this.tapBottomCenter = ReaderAction.toggleMenu,
    this.tapBottomRight = ReaderAction.nextPage,
    this.layout = TapZoneLayout.three,
    this.leftBoundary = 0.33,
    this.rightBoundary = 0.67,
    this.rowBoundary = 0.5,
    this.doubleTap = ReaderAction.none,
    this.longPress = ReaderAction.favoritePage,
    this.longPressMenu = true,
  });

  final ReaderAction tapLeft;
  final ReaderAction tapCenter;
  final ReaderAction tapRight;
  final ReaderAction tapTopLeft;
  final ReaderAction tapTopCenter;
  final ReaderAction tapTopRight;
  final ReaderAction tapBottomLeft;
  final ReaderAction tapBottomCenter;
  final ReaderAction tapBottomRight;
  final TapZoneLayout layout;
  final double leftBoundary;
  final double rightBoundary;
  final double rowBoundary;
  final ReaderAction doubleTap;
  final ReaderAction longPress;

  /// 默认保留页面菜单；关闭后执行用户配置的长按动作。
  final bool longPressMenu;

  bool get hasMenuGesture {
    const menu = ReaderAction.toggleMenu;
    return doubleTap == menu ||
        (!longPressMenu && longPress == menu) ||
        switch (layout) {
          TapZoneLayout.three =>
            tapLeft == menu || tapCenter == menu || tapRight == menu,
          TapZoneLayout.six =>
            tapTopLeft == menu ||
                tapTopCenter == menu ||
                tapTopRight == menu ||
                tapBottomLeft == menu ||
                tapBottomCenter == menu ||
                tapBottomRight == menu,
        };
  }

  GestureMapping copyWith({
    ReaderAction? tapLeft,
    ReaderAction? tapCenter,
    ReaderAction? tapRight,
    ReaderAction? tapTopLeft,
    ReaderAction? tapTopCenter,
    ReaderAction? tapTopRight,
    ReaderAction? tapBottomLeft,
    ReaderAction? tapBottomCenter,
    ReaderAction? tapBottomRight,
    TapZoneLayout? layout,
    double? leftBoundary,
    double? rightBoundary,
    double? rowBoundary,
    ReaderAction? doubleTap,
    ReaderAction? longPress,
    bool? longPressMenu,
  }) => GestureMapping(
    tapLeft: tapLeft ?? this.tapLeft,
    tapCenter: tapCenter ?? this.tapCenter,
    tapRight: tapRight ?? this.tapRight,
    tapTopLeft: tapTopLeft ?? this.tapTopLeft,
    tapTopCenter: tapTopCenter ?? this.tapTopCenter,
    tapTopRight: tapTopRight ?? this.tapTopRight,
    tapBottomLeft: tapBottomLeft ?? this.tapBottomLeft,
    tapBottomCenter: tapBottomCenter ?? this.tapBottomCenter,
    tapBottomRight: tapBottomRight ?? this.tapBottomRight,
    layout: layout ?? this.layout,
    leftBoundary: leftBoundary ?? this.leftBoundary,
    rightBoundary: rightBoundary ?? this.rightBoundary,
    rowBoundary: rowBoundary ?? this.rowBoundary,
    doubleTap: doubleTap ?? this.doubleTap,
    longPress: longPress ?? this.longPress,
    longPressMenu: longPressMenu ?? this.longPressMenu,
  );

  TapZone zoneAt(double x, double y) {
    final left = _fraction(leftBoundary, 0.33).clamp(0.1, 0.8);
    final right = _fraction(rightBoundary, 0.67).clamp(left + 0.1, 0.9);
    final column = x < left ? 0 : (x >= right ? 2 : 1);
    if (layout == TapZoneLayout.three) {
      return [TapZone.left, TapZone.center, TapZone.right][column];
    }
    final row = y < _fraction(rowBoundary, 0.5).clamp(0.1, 0.9) ? 0 : 1;
    return [
      TapZone.topLeft,
      TapZone.topCenter,
      TapZone.topRight,
      TapZone.bottomLeft,
      TapZone.bottomCenter,
      TapZone.bottomRight,
    ][row * 3 + column];
  }

  ReaderAction actionFor(TapZone zone) => switch (zone) {
    TapZone.left => tapLeft,
    TapZone.center => tapCenter,
    TapZone.right => tapRight,
    TapZone.topLeft => tapTopLeft,
    TapZone.topCenter => tapTopCenter,
    TapZone.topRight => tapTopRight,
    TapZone.bottomLeft => tapBottomLeft,
    TapZone.bottomCenter => tapBottomCenter,
    TapZone.bottomRight => tapBottomRight,
  };

  GestureMapping withZoneAction(TapZone zone, ReaderAction action) =>
      switch (zone) {
        TapZone.left => copyWith(tapLeft: action),
        TapZone.center => copyWith(tapCenter: action),
        TapZone.right => copyWith(tapRight: action),
        TapZone.topLeft => copyWith(tapTopLeft: action),
        TapZone.topCenter => copyWith(tapTopCenter: action),
        TapZone.topRight => copyWith(tapTopRight: action),
        TapZone.bottomLeft => copyWith(tapBottomLeft: action),
        TapZone.bottomCenter => copyWith(tapBottomCenter: action),
        TapZone.bottomRight => copyWith(tapBottomRight: action),
      };

  Map<String, dynamic> toJson() => {
    'version': 2,
    'tapLeft': tapLeft.name,
    'tapCenter': tapCenter.name,
    'tapRight': tapRight.name,
    'tapTopLeft': tapTopLeft.name,
    'tapTopCenter': tapTopCenter.name,
    'tapTopRight': tapTopRight.name,
    'tapBottomLeft': tapBottomLeft.name,
    'tapBottomCenter': tapBottomCenter.name,
    'tapBottomRight': tapBottomRight.name,
    'layout': layout.name,
    'leftBoundary': leftBoundary,
    'rightBoundary': rightBoundary,
    'rowBoundary': rowBoundary,
    'doubleTap': doubleTap.name,
    'longPress': longPress.name,
    'longPressMenu': longPressMenu,
  };

  factory GestureMapping.fromJson(Map<String, dynamic> json) {
    final legacy = json['version'] != 2;
    final doubleTap = _of(json['doubleTap'], ReaderAction.none);
    final longPress = _of(json['longPress'], ReaderAction.favoritePage);
    final left = _fraction(json['leftBoundary'], 0.33).clamp(0.1, 0.8);
    return GestureMapping(
      tapLeft: _of(json['tapLeft'], ReaderAction.previousPage),
      tapCenter: _of(json['tapCenter'], ReaderAction.toggleMenu),
      tapRight: _of(json['tapRight'], ReaderAction.nextPage),
      tapTopLeft: _of(json['tapTopLeft'], ReaderAction.previousPage),
      tapTopCenter: _of(json['tapTopCenter'], ReaderAction.toggleMenu),
      tapTopRight: _of(json['tapTopRight'], ReaderAction.nextPage),
      tapBottomLeft: _of(json['tapBottomLeft'], ReaderAction.previousPage),
      tapBottomCenter: _of(json['tapBottomCenter'], ReaderAction.toggleMenu),
      tapBottomRight: _of(json['tapBottomRight'], ReaderAction.nextPage),
      layout: json['layout'] == 'six' ? TapZoneLayout.six : TapZoneLayout.three,
      leftBoundary: left,
      rightBoundary: _fraction(
        json['rightBoundary'],
        0.67,
      ).clamp(left + 0.1, 0.9),
      rowBoundary: _fraction(json['rowBoundary'], 0.5).clamp(0.1, 0.9),
      // 仅迁移历史默认，新的用户选择必须可往返保存。
      doubleTap: legacy && doubleTap == ReaderAction.toggleZoom
          ? ReaderAction.none
          : doubleTap,
      longPress: legacy && longPress == ReaderAction.toggleMenu
          ? ReaderAction.favoritePage
          : longPress,
      longPressMenu: json['longPressMenu'] is bool
          ? json['longPressMenu'] as bool
          : true,
    );
  }

  static double _fraction(Object? value, double fallback) =>
      value is num && value.isFinite ? value.toDouble() : fallback;

  static ReaderAction _of(Object? name, ReaderAction fallback) {
    for (final action in ReaderAction.values) {
      if (action.name == name) return action;
    }
    return fallback;
  }
}
