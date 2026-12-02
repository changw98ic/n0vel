import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../di/service_registry.dart';

class WorkbenchPluginCommand {
  const WorkbenchPluginCommand({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.category,
    required this.icon,
    required this.onExecute,
  });

  final String id;
  final String title;
  final String subtitle;
  final String category;
  final IconData icon;
  final VoidCallback onExecute;
}

class WorkbenchPluginPanelSpec {
  const WorkbenchPluginPanelSpec({
    required this.id,
    required this.label,
    required this.icon,
    required this.builder,
  });

  final String id;
  final String label;
  final IconData icon;
  final Widget Function(BuildContext context, WidgetRef ref) builder;
}

abstract interface class N0velPlugin {
  String get id;
  String get displayName;
  String get description;
  String get category;
  bool get defaultEnabled;

  void registerServices(ServiceRegistry registry);
  void registerRoutes();
  List<WorkbenchPluginPanelSpec> workbenchPanels();
  Widget? buildWorkbenchOverlayBanner(BuildContext context, WidgetRef ref);
  List<WorkbenchPluginCommand> commandPaletteEntries(
    BuildContext context,
    WidgetRef ref,
  );
}
