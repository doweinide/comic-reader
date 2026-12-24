import 'package:flutter/widgets.dart';

import '../../../platform/platform_capabilities.dart';
import '../../../shared/widgets/app_page_layout.dart';

/// Phones, tablets and compact desktop windows use the stacked sync layout.
bool usesMobileSyncLayout(
  BuildContext context,
  PlatformCapabilities platform,
) =>
    platform.isMobile ||
    MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
