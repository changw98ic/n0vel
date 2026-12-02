import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../di/service_registry.dart';
import '../state/app_settings_store.dart';
import 'n0vel_plugin.dart';

class WorkbenchPluginHost extends ChangeNotifier {
  WorkbenchPluginHost({
    required AppSettingsStore settingsStore,
    required ServiceRegistry registry,
    required Iterable<N0velPlugin> plugins,
  }) : _settingsStore = settingsStore,
       _registry = registry,
       _pluginsById = {for (final plugin in plugins) plugin.id: plugin} {
    _syncEnabledPlugins();
    _settingsStore.addListener(_syncEnabledPlugins);
  }

  final AppSettingsStore _settingsStore;
  final ServiceRegistry _registry;
  final Map<String, N0velPlugin> _pluginsById;
  final Set<String> _registeredServices = {};
  final Set<String> _registeredRoutes = {};
  Set<String> _activePluginIds = const {};

  List<N0velPlugin> get plugins => List.unmodifiable(_pluginsById.values);

  bool isEnabled(String pluginId) => _activePluginIds.contains(pluginId);

  List<N0velPlugin> get enabledPlugins =>
      List.unmodifiable(_activePluginIds.map((id) => _pluginsById[id]!));

  Future<void> setPluginEnabled(String pluginId, bool enabled) async {
    if (!_pluginsById.containsKey(pluginId)) {
      throw ArgumentError.value(pluginId, 'pluginId', 'Unknown plugin');
    }
    final result = await _settingsStore.setPluginEnabled(pluginId, enabled);
    if (!result.succeededWithoutWarnings) {
      throw StateError(result.detail ?? '无法保存插件设置。');
    }
  }

  void _syncEnabledPlugins() {
    final settings = _settingsStore.snapshot;
    final activeIds = <String>{};
    for (final plugin in _pluginsById.values) {
      final id = plugin.id;
      if (settings.disabledPluginIds.contains(id) ||
          (!settings.enabledPluginIds.contains(id) && !plugin.defaultEnabled)) {
        continue;
      }
      if (!_registeredServices.contains(id)) {
        plugin.registerServices(_registry);
        _registeredServices.add(id);
      }
      if (!_registeredRoutes.contains(id)) {
        plugin.registerRoutes();
        _registeredRoutes.add(id);
      }
      activeIds.add(id);
    }
    if (setEquals(_activePluginIds, activeIds)) return;
    _activePluginIds = activeIds;
    notifyListeners();
  }

  List<WorkbenchPluginPanelSpec> activeWorkbenchPanels() => [
    for (final plugin in enabledPlugins) ...plugin.workbenchPanels(),
  ];

  List<Widget> buildWorkbenchOverlayBanners(
    BuildContext context,
    WidgetRef ref,
  ) => [
    for (final plugin in enabledPlugins)
      if (plugin.buildWorkbenchOverlayBanner(context, ref)
          case final Widget banner)
        banner,
  ];

  List<WorkbenchPluginCommand> activeCommandPaletteEntries(
    BuildContext context,
    WidgetRef ref,
  ) => [
    for (final plugin in enabledPlugins)
      ...plugin.commandPaletteEntries(context, ref),
  ];

  @override
  void dispose() {
    _settingsStore.removeListener(_syncEnabledPlugins);
    super.dispose();
  }
}
