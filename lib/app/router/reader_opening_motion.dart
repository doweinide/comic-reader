import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// The reader's book-opening scene uses its own clock on native Android.
/// Flutter also uses the Android window transition scale for its motion hint.
bool readerOpeningUsesOwnClock(BuildContext context) =>
    !kIsWeb && Theme.of(context).platform == TargetPlatform.android;

bool canPlayReaderOpening(BuildContext context) {
  final accessibility =
      WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
  return !accessibility.reduceMotion &&
      (readerOpeningUsesOwnClock(context) ||
          !MediaQuery.disableAnimationsOf(context));
}
