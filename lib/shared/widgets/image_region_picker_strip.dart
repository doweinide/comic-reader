part of 'image_region_picker.dart';

/// Physical page numbers are contiguous; even a very long stored range only
/// needs its endpoints until individual page dimensions are requested.
class _PickerPageRange extends ListBase<int> {
  _PickerPageRange(this.first, this.last);

  @override
  final int first;
  @override
  final int last;
  @override
  int get length => (last - first).abs() + 1;
  @override
  int operator [](int index) {
    RangeError.checkValidIndex(index, this);
    return first + (last >= first ? index : -index);
  }

  @override
  set length(int value) => throw UnsupportedError('Fixed page range');
  @override
  void operator []=(int index, int value) =>
      throw UnsupportedError('Fixed page range');
}

/// Original page geometry in visual order. Prefix lengths allow a long cover
/// to locate the visible pages without visiting every image on each pan.
class _PickerStrip {
  _PickerStrip(this.sizes, this.axis) {
    final vertical = axis == Axis.vertical;
    final breadth = vertical ? sizes.first.width : sizes.first.height;
    var length = 0.0;
    for (final page in sizes) {
      length += vertical
          ? breadth / page.aspectRatio
          : breadth * page.aspectRatio;
      _ends.add(length);
    }
    size = vertical ? Size(breadth, length) : Size(length, breadth);
  }

  final List<Size> sizes;
  final Axis axis;
  final _ends = <double>[];
  late final Size size;

  Rect frame(int first, int last) {
    final from = first == 0 ? 0.0 : _ends[first - 1] / _ends.last;
    final to = _ends[last] / _ends.last;
    return axis == Axis.vertical
        ? Rect.fromLTRB(0, from, 1, to)
        : Rect.fromLTRB(from, 0, to, 1);
  }

  Rect localCrop(Rect crop, int first, int last) {
    final bounds = frame(first, last);
    return Rect.fromPoints(
      _fractionInImage(crop.topLeft, bounds),
      _fractionInImage(crop.bottomRight, bounds),
    ).intersect(_fullRegion);
  }

  ({int first, int last}) visiblePages(Rect crop) {
    int at(double fraction, {required bool trailing}) {
      final pos = fraction * _ends.last;
      var low = 0, high = _ends.length - 1;
      while (low < high) {
        final mid = (low + high) ~/ 2;
        if (_ends[mid] < pos || (!trailing && _ends[mid] == pos)) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      return low;
    }

    final vertical = axis == Axis.vertical;
    return (
      first: at(vertical ? crop.top : crop.left, trailing: false),
      last: at(vertical ? crop.bottom : crop.right, trailing: true),
    );
  }
}

/// At editing scale each visible page has an independent preview. When zoomed
/// far out, neighboring pages are batched into a bounded number of previews.
class _PickerStripCanvas extends StatelessWidget {
  const _PickerStripCanvas({
    required this.strip,
    required this.image,
    required this.stageSize,
    required this.transform,
    required this.source,
    required this.cachedImage,
  });

  final _PickerStrip strip;
  final Rect image;
  final Size stageSize;
  final TransformationController transform;
  final ImageRegionPageSource Function(int first, int last) source;
  final RegionImage? Function(int index) cachedImage;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Matrix4>(
    valueListenable: transform,
    builder: (context, matrix, _) {
      final displayed = MatrixUtils.transformRect(matrix, image);
      final visible = displayed.intersect(Offset.zero & stageSize);
      if (visible.isEmpty) return const SizedBox.shrink();
      final range = strip.visiblePages(
        Rect.fromPoints(
          _fractionInImage(visible.topLeft, displayed),
          _fractionInImage(visible.bottomRight, displayed),
        ),
      );
      var groupSize = 1;
      while (groupSize * 8 < range.last - range.first + 1) {
        groupSize *= 2;
      }
      final children = <Widget>[];
      final localImage = Offset.zero & image.size;
      final firstGroup = range.first ~/ groupSize * groupSize;
      for (var i = firstGroup; i <= range.last; i += groupSize) {
        final last = math.min(i + groupSize - 1, strip.sizes.length - 1);
        final pages = source(i, last);
        final cached = i == last ? cachedImage(i) : null;
        children.add(
          Positioned.fromRect(
            key: ValueKey(pages.identity),
            rect: _regionInImage(strip.frame(i, last), localImage),
            child: cached != null
                ? RawImage(
                    image: cached.image,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                    invertColors:
                        MediaQuery.maybeInvertColorsOf(context) ?? false,
                  )
                : ImageRegionPreview.source(
                    source: pages,
                    axis: strip.axis,
                    crop: _fullRegion,
                    maxDimension: 2048,
                    errorFallback: const Center(child: Icon(AppIcons.imageOff)),
                  ),
          ),
        );
      }
      return Stack(fit: StackFit.expand, children: children);
    },
  );
}
