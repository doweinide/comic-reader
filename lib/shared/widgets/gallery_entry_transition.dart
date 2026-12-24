import 'package:flutter/widgets.dart';

/// Opens the gallery once its first entrance finishes, then retains its content
/// when another route covers it. Loading follows the actual animations.
class GalleryEntryTransition extends StatefulWidget {
  const GalleryEntryTransition({super.key, required this.builder});

  final Widget Function(BuildContext context, bool ready) builder;

  static Widget withEntrance(Widget child, Animation<double> animation) =>
      _GalleryEntrance(animation: animation, child: child);

  /// The desktop collections and bookmarks share a route and fade its body.
  static Widget fadeIn(Widget child, Animation<double> animation) =>
      FadeTransition(
        opacity: animation,
        child: withEntrance(RepaintBoundary(child: child), animation),
      );

  @override
  State<GalleryEntryTransition> createState() => _GalleryEntryTransitionState();
}

class _GalleryEntrance extends InheritedWidget {
  const _GalleryEntrance({required this.animation, required super.child});
  final Animation<double> animation;

  @override
  bool updateShouldNotify(_GalleryEntrance oldWidget) =>
      oldWidget.animation != animation;
}

class _GalleryEntryTransitionState extends State<GalleryEntryTransition> {
  ModalRoute<dynamic>? _route;
  Animation<double>? _entrance, _cover, _contentEntrance;
  bool _visible = false;
  bool _ready = false;
  bool _scheduled = false;

  bool get _settled =>
      // Hero pre-layout temporarily exposes a completed animation offstage.
      _route?.offstage != true &&
      (_entrance == null || _entrance!.isCompleted) &&
      (_cover == null || _cover!.isDismissed) &&
      (_contentEntrance == null || _contentEntrance!.isCompleted);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _detach();
    final route = _route = ModalRoute.of(context);
    _visible =
        (route?.isCurrent ?? true) && TickerMode.valuesOf(context).enabled;
    _entrance = route?.animation;
    _cover = route?.secondaryAnimation;
    _contentEntrance = context
        .dependOnInheritedWidgetOfExactType<_GalleryEntrance>()
        ?.animation;
    if (_visible &&
        ((MediaQuery.maybeDisableAnimationsOf(context) ?? false) || _settled)) {
      _detach();
      _ready = true;
      return;
    }
    for (final animation in [_entrance, _cover, _contentEntrance]) {
      animation?.addStatusListener(_onStatus);
    }
  }

  void _detach() {
    for (final animation in [_entrance, _cover, _contentEntrance]) {
      animation?.removeStatusListener(_onStatus);
    }
    _entrance = _cover = _contentEntrance = null;
  }

  void _onStatus(AnimationStatus _) {
    if (!_visible || !_settled || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || _ready || !_visible || !_settled) return;
      _detach();
      setState(() => _ready = true);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _ready);
}
