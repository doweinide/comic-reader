import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../features/reader/presentation/widgets/reader_opening_frame.dart';
import 'reader_opening_motion.dart';
import 'reader_search_cover.dart';

const _coverDuration = Duration(milliseconds: 400);
const _coverCurve = Curves.fastOutSlowIn;

/// A selection hands the search thumbnail directly to the existing reader.
class ReaderSearchRoutePage extends MaterialPage<void> {
  const ReaderSearchRoutePage({
    required super.key,
    required super.name,
    required super.child,
  });

  static void prepareOpening(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route is _ReaderSearchRoute) route._openingResult = true;
  }

  @override
  Route<void> createRoute(BuildContext context) => _ReaderSearchRoute(this);
}

class _ReaderSearchRoute extends PageRoute<void>
    with MaterialRouteTransitionMixin<void> {
  _ReaderSearchRoute(ReaderSearchRoutePage page) : super(settings: page);

  bool _openingResult = false;

  @override
  bool get maintainState => true;

  @override
  Duration get reverseTransitionDuration =>
      _openingResult ? Duration.zero : super.reverseTransitionDuration;

  @override
  Widget buildContent(BuildContext context) =>
      (settings as ReaderSearchRoutePage).child;
}

/// Keep the same page identity when a reader search replaces the current book.
class ReaderRoutePage extends MaterialPage<void> {
  const ReaderRoutePage({
    required super.key,
    required super.name,
    required super.arguments,
    required super.restorationId,
    required Widget reader,
    required this.coverTag,
    this.searchCover,
  }) : super(
         allowSnapshotting: coverTag == null && searchCover == null,
         child: reader,
       );

  final Object? coverTag;
  final ReaderSearchCover? searchCover;

  @override
  Route<void> createRoute(BuildContext context) => _ReaderRoute(this);
}

class _ReaderRoute extends PageRoute<void>
    with MaterialRouteTransitionMixin<void> {
  _ReaderRoute(ReaderRoutePage page)
    : _opensFromCover =
          page.coverTag != null || page.searchCover?.available == true,
      super(settings: page, allowSnapshotting: page.allowSnapshotting);

  final bool _opensFromCover;

  bool get _hasCoverSource {
    final page = settings as ReaderRoutePage;
    return page.coverTag != null || page.searchCover?.hasSource == true;
  }

  bool get _androidCover =>
      _hasCoverSource && readerOpeningUsesOwnClock(navigator!.context);

  // Keep the source card fixed while the reader moves to or from it.
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) =>
      !_hasCoverSource && super.canTransitionFrom(previousRoute);

  @override
  bool get maintainState => true;

  @override
  Widget buildContent(BuildContext context) {
    final page = settings as ReaderRoutePage;
    return _ReaderOpeningScene(
      // HeroController temporarily reports a completed animation while laying
      // out an offstage destination. Keep the actual push progress here.
      animation: controller!.view,
      closeFromCover: _hasCoverSource,
      popGestureInProgress: () => popGestureInProgress,
      coverTag: page.coverTag,
      searchCover: page.searchCover,
      reader: page.child,
    );
  }

  @override
  Duration get transitionDuration =>
      _opensFromCover ? _coverDuration : super.transitionDuration;

  @override
  Simulation? createSimulation({required bool forward}) {
    if (!forward && _androidCover) {
      return _ReaderOpeningClock(
        _coverDuration,
        reverseFrom: controller!.value,
      );
    }
    if (forward &&
        _opensFromCover &&
        readerOpeningUsesOwnClock(navigator!.context)) {
      return _ReaderOpeningClock(_coverDuration);
    }
    return super.createSimulation(forward: forward);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Let Android commit a normal system pop. Installing the Material
    // predictive gesture here would move the route independently of the Hero.
    if (_androidCover) return child;
    final coverTransition = switch (animation.status) {
      AnimationStatus.forward => _opensFromCover,
      AnimationStatus.reverse => _hasCoverSource,
      _ => false,
    };
    return super.buildTransitions(
      context,
      coverTransition && !popGestureInProgress
          ? kAlwaysCompleteAnimation
          : animation,
      secondaryAnimation,
      child,
    );
  }
}

/// Drive Android cover transitions independently of the window scale.
class _ReaderOpeningClock extends Simulation {
  _ReaderOpeningClock(Duration duration, {this.reverseFrom})
    : _seconds = duration.inMicroseconds / Duration.microsecondsPerSecond;

  final double _seconds;
  final double? reverseFrom;

  @override
  double x(double time) =>
      (reverseFrom == null ? time / _seconds : reverseFrom! - time / _seconds)
          .clamp(0.0, 1.0);

  @override
  double dx(double time) =>
      isDone(time) ? 0 : (reverseFrom == null ? 1 : -1) / _seconds;

  @override
  bool isDone(double time) => time >= _seconds * (reverseFrom ?? 1);
}

class _ReaderOpeningScene extends StatefulWidget {
  const _ReaderOpeningScene({
    required this.animation,
    required this.closeFromCover,
    required this.popGestureInProgress,
    required this.coverTag,
    required this.searchCover,
    required this.reader,
  });

  final Animation<double> animation;
  final bool closeFromCover;
  final bool Function() popGestureInProgress;
  final Object? coverTag;
  final ReaderSearchCover? searchCover;
  final Widget reader;

  @override
  State<_ReaderOpeningScene> createState() => _ReaderOpeningSceneState();
}

class _ReaderOpeningSceneState extends State<_ReaderOpeningScene>
    with SingleTickerProviderStateMixin {
  late final _replacement = AnimationController(
    duration: _coverDuration,
    vsync: this,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_onReplacementStatus);
  _CoverFlightTween? _heroFlight;
  MaterialRectArcTween? _closingFlight;
  ReaderSearchCover? _searchCover;
  Widget? _searchArtwork;
  bool _hasReaderFrame = true;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_onRouteStatus);
    _hasReaderFrame = widget.coverTag == null;
    if (widget.animation.isCompleted) {
      widget.searchCover?.discardIfUnclaimed();
    } else {
      _takeSearchCover(widget.searchCover);
    }
  }

  @override
  void didUpdateWidget(_ReaderOpeningScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchCover != oldWidget.searchCover &&
        _takeSearchCover(widget.searchCover)) {
      // A reader search replaces the mounted reader page to save its session
      // normally. The local clock plays the same scene without another route.
      _replacement.forward(from: 0);
    }
  }

  bool _takeSearchCover(ReaderSearchCover? cover) {
    final artwork = cover?.takeArtwork();
    if (artwork == null) return false;
    _releaseSearchCover();
    _searchCover = cover;
    _searchArtwork = artwork;
    _hasReaderFrame = false;
    return true;
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse) {
      _replacement.stop();
      if (_searchCover == null && !widget.popGestureInProgress()) {
        _takeSearchCover(widget.searchCover?.captureReturn());
      }
    } else if (status == AnimationStatus.completed) {
      _heroFlight = null;
      _closingFlight = null;
      _releaseSearchCover();
    }
  }

  void _onReplacementStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _releaseSearchCover();
  }

  void _releaseSearchCover() {
    _searchArtwork = null;
    _searchCover?.dispose();
    _searchCover = null;
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onRouteStatus);
    _replacement.dispose();
    _releaseSearchCover();
    super.dispose();
  }

  Widget _coverShuttle(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) {
    final cover = direction == HeroFlightDirection.push ? from : to;
    final box = cover.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return const SizedBox.shrink();
    final size = box.size;
    if (size.isEmpty) return const SizedBox.shrink();
    if (widget.closeFromCover &&
        !widget.popGestureInProgress() &&
        direction == HeroFlightDirection.pop) {
      final overlay =
          Navigator.of(context).overlay!.context.findRenderObject()
              as RenderBox;
      _closingFlight = MaterialRectArcTween(
        begin: Offset.zero & overlay.size,
        end: MatrixUtils.transformRect(
          box.getTransformTo(overlay),
          Offset.zero & size,
        ),
      );
    }
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: (cover.widget as Hero).child),
      builder: (_, child) => _openingCover(size, animation.value, child!),
    );
  }

  bool _isReaderFramePending() => !_hasReaderFrame;
  void _onReaderReady() => _hasReaderFrame = true;

  @override
  Widget build(BuildContext context) {
    final tag = widget.coverTag;
    final animation = widget.animation;
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
        animation: Listenable.merge([animation, _replacement]),
        child: RepaintBoundary(child: widget.reader),
        builder: (context, child) {
          final closing =
              widget.closeFromCover &&
              !widget.popGestureInProgress() &&
              animation.status == AnimationStatus.reverse &&
              (tag != null || _searchCover != null);
          final opening =
              _replacement.isAnimating ||
              (animation.status == AnimationStatus.forward &&
                  !widget.popGestureInProgress() &&
                  (tag != null || _searchCover != null));
          final t = _coverCurve.transform(
            _replacement.isAnimating ? _replacement.value : animation.value,
          );
          final source = _searchCover?.bounds;
          final flight = !opening && !closing
              ? null
              : source == null
              ? _heroFlight
              : _CoverFlightTween(
                  begin: source,
                  end: Offset.zero & constraints.biggest,
                );
          // The destination Hero owns the pop tween. Mirror MaterialApp's
          // arc using the current card bounds, which can change while reading.
          final bounds = _closingFlight?.lerp(1 - t) ?? flight?.lerp(t);
          final viewport = _closingFlight?.begin ?? flight?.end;
          final page = viewport == null || bounds == null || bounds.isEmpty
              ? null
              : bounds.shift(-viewport.topLeft);
          final hasPage = page != null && viewport != null;
          // Keep decoding and layout at a stable viewport size during the flight.
          final transform = Matrix4.identity();
          if (hasPage) {
            final scale = math.max(
              page.width / viewport.width,
              page.height / viewport.height,
            );
            final origin =
                page.center - viewport.size.center(Offset.zero) * scale;
            transform
              ..translateByDouble(origin.dx, origin.dy, 0, 1)
              ..scaleByDouble(scale, scale, 1, 1);
          }
          return Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                ignoring: opening || closing,
                child: Opacity(
                  opacity: (opening || closing) && !hasPage ? t : 1,
                  child: ClipRRect(
                    clipper: hasPage ? _OpeningPageClip(page, t) : null,
                    clipBehavior: hasPage ? Clip.antiAlias : Clip.none,
                    child: Transform(
                      transform: transform,
                      child: ReaderOpeningFrame(
                        inFlight: opening,
                        isPending: _isReaderFramePending,
                        onReady: _onReaderReady,
                        child: child!,
                      ),
                    ),
                  ),
                ),
              ),
              if (tag != null)
                IgnorePointer(
                  child: Hero(
                    tag: tag,
                    curve: _coverCurve,
                    reverseCurve: widget.closeFromCover ? _coverCurve : null,
                    createRectTween: (begin, end) {
                      final flight = _CoverFlightTween(begin: begin, end: end);
                      if (animation.status == AnimationStatus.forward) {
                        _heroFlight = flight;
                      }
                      return flight;
                    },
                    flightShuttleBuilder: _coverShuttle,
                    child: const SizedBox.expand(),
                  ),
                ),
              if ((opening || closing) &&
                  source != null &&
                  _searchArtwork != null)
                Positioned.fromRect(
                  rect: bounds!,
                  child: IgnorePointer(
                    child: _openingCover(source.size, t, _searchArtwork!),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CoverFlightTween extends RectTween {
  _CoverFlightTween({super.begin, super.end});

  @override
  Rect? lerp(double t) {
    final rect = super.lerp(t);
    final start = begin;
    final target = end;
    if (rect == null || start == null || target == null) return rect;
    // Ease the spine into the left edge before the cover disappears. Keep
    // the far edge on its own path so right-hand cards never pull backwards.
    if (target.left >= start.left) return rect;
    final travel = const Interval(
      0,
      .78,
      curve: Cubic(.33, .33, .67, 1),
    ).transform(t);
    final left = lerpDouble(start.left, target.left, travel)!;
    return Rect.fromLTRB(left, rect.top, rect.right, rect.bottom);
  }
}

class _OpeningPageClip extends CustomClipper<RRect> {
  const _OpeningPageClip(this.rect, this.progress);

  final Rect rect;
  final double progress;

  @override
  RRect getClip(Size size) =>
      RRect.fromRectAndRadius(rect, _openingRadius(progress));

  @override
  bool shouldReclip(_OpeningPageClip oldClipper) =>
      rect != oldClipper.rect || progress != oldClipper.progress;
}

Radius _openingRadius(double t) => Radius.circular(10 * (1 - t));

Widget _openingCover(Size size, double progress, Widget artwork) {
  final t = progress.clamp(0.0, 1.0);
  final turn = const Interval(.04, 1).transform(t);
  return ExcludeSemantics(
    child: LayoutBuilder(
      key: const ValueKey('reader-cover-opening'),
      builder: (context, constraints) {
        // Fit the rotating plane to the page height. Crop the artwork before
        // rotating it so the spine stays full-height even on narrow phones.
        final height = constraints.maxHeight;
        final width = math.min(constraints.maxWidth, height * size.aspectRatio);
        if (width <= 0) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: width,
            height: height,
            child: Opacity(
              opacity:
                  1 - const Interval(.78, 1, curve: Curves.easeIn).transform(t),
              child: Transform(
                alignment: Alignment.centerLeft,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .26 / width)
                  ..rotateY(math.pi / 2 * turn),
                child: ClipRRect(
                  borderRadius: BorderRadius.all(_openingRadius(t)),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        stops: const [0, .22, 1],
                        colors: [
                          Colors.black.withValues(alpha: .35 * turn),
                          Colors.transparent,
                          Colors.black.withValues(alpha: .14 * turn),
                        ],
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox.fromSize(size: size, child: artwork),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
