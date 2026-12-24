import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/reader_color_tuning.dart';

typedef ReaderColorPreview = ({String chapterPath, ReaderColorTuning tuning});

/// A draft is visible only on the chapter that opened the editor.
final readerColorPreviewProvider =
    StateProvider.autoDispose<ReaderColorPreview?>((ref) => null);
