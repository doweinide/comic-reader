import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AppStorageLocations {
  const AppStorageLocations({
    this.cacheDirectories = const [],
    this.preferenceDirectories = const [],
    this.preferenceFiles = const [],
    this.cacheLocationUnavailable = false,
    this.preferenceLocationUnavailable = false,
  });

  final List<Directory> cacheDirectories;
  final List<Directory> preferenceDirectories;
  final List<File> preferenceFiles;
  final bool cacheLocationUnavailable;
  final bool preferenceLocationUnavailable;
}

Future<AppStorageLocations> getAppStorageLocations(Directory appSupport) async {
  final caches = <Directory>[];
  final preferenceDirectories = <Directory>[];
  final preferenceFiles = <File>[];
  var cacheUnavailable = false;
  var preferencesUnavailable = false;

  try {
    // On Windows the temporary directory is shared. Path provider exposes a
    // separate per-app cache there, and app-specific temporary paths on mobile
    // and macOS.
    caches.add(
      Platform.isWindows || Platform.isLinux
          ? await getApplicationCacheDirectory()
          : await getTemporaryDirectory(),
    );
  } on Exception {
    cacheUnavailable = true;
  }

  if (Platform.isAndroid) {
    preferenceDirectories.add(
      Directory('${appSupport.parent.path}/shared_prefs'),
    );
  }
  if (Platform.isIOS || Platform.isMacOS) {
    // The Apple open-document bridge stages files in the native temp directory.
    caches.add(Directory('${Directory.systemTemp.path}/incoming-open'));
    try {
      final library = await getLibraryDirectory();
      final package = await PackageInfo.fromPlatform();
      if (package.packageName.isNotEmpty) {
        preferenceFiles.add(
          File('${library.path}/Preferences/${package.packageName}.plist'),
        );
      } else {
        preferencesUnavailable = true;
      }
    } on Exception {
      preferencesUnavailable = true;
    }
  }

  return AppStorageLocations(
    cacheDirectories: caches,
    preferenceDirectories: preferenceDirectories,
    preferenceFiles: preferenceFiles,
    cacheLocationUnavailable: cacheUnavailable,
    preferenceLocationUnavailable: preferencesUnavailable,
  );
}
