import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../files/presentation/providers/file_system_providers.dart';
import '../../data/services/page_exporter_impl.dart';
import '../../domain/contracts/page_exporter.dart';
import 'reader_controller.dart';

final pageExporterProvider = Provider<PageExporter>(
  (ref) => PageExporterImpl(
    engine: ref.watch(readerEngineProvider),
    shareDirectory: Directory(
      '${ref.watch(managedStorageBaseDirProvider).path}/shares',
    ),
  ),
);
