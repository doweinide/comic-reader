import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../application/services/ai_organization_service.dart';
import '../../data/local/ai_api_settings_store.dart';
import '../../data/repositories/ai_organization_store.dart';
import '../../data/services/ai_api_client.dart';
import '../../domain/ai_organization.dart';
import 'library_providers.dart';

final aiApiSettingsStoreProvider = Provider<AiApiSettingsStore>(
  (ref) => AiApiSettingsStore(ref.watch(secureStorageProvider)),
);

final aiOrganizationClientFactoryProvider =
    Provider<AiOrganizationClient Function(AiApiConfig)>(
      (ref) => OpenAiOrganizationClient.new,
    );

final aiOrganizationServiceProvider = Provider<AiOrganizationService>(
  (ref) => AiOrganizationService(
    AiOrganizationStore(
      ref.watch(appDatabaseProvider),
      ref.watch(libraryLocalDataSourceProvider),
    ),
  ),
);
