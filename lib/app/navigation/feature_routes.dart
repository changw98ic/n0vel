import '../../features/search/presentation/fulltext_search_page.dart';
import '../../features/characters/presentation/character_library_page.dart';
import '../../features/import_export/presentation/project_import_export_page.dart';
import '../../features/reading/presentation/reading_mode_page.dart';
import '../../features/scenes/presentation/scene_management_page.dart';
import '../../features/style/presentation/reference_materials_page.dart';
import '../../features/work_settings/presentation/work_settings_hub_page.dart';
import '../../features/worldbuilding/presentation/worldbuilding_page.dart';
import 'app_navigator.dart';
import 'reading_route_data.dart';

void registerFeatureRoutes() {
  AppNavigator.register(
    AppRoutes.characters,
    (context, args) =>
        CharacterLibraryPage(initialCharacterId: args is String ? args : null),
  );
  AppNavigator.register(
    AppRoutes.worldbuilding,
    (context, _) => const WorldbuildingPage(),
  );
  AppNavigator.register(
    AppRoutes.scenes,
    (context, _) => const SceneManagementPage(),
  );
  AppNavigator.register(
    AppRoutes.style,
    (context, _) => const ReferenceMaterialsPage(),
  );
  AppNavigator.register(
    AppRoutes.workSettingsHub,
    (context, _) => const WorkSettingsHubPage(),
  );
  AppNavigator.register(
    AppRoutes.importExport,
    (context, _) => const ProjectImportExportPage(),
  );
  AppNavigator.register(AppRoutes.reading, (context, args) {
    return ReadingModePage(session: args as ReadingSessionData?);
  });
  AppNavigator.register(
    AppRoutes.fulltextSearch,
    (context, _) => const FulltextSearchPage(),
  );
}
