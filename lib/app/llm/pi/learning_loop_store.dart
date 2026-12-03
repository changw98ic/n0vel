import 'package:flutter/foundation.dart';

import 'pi_sidecar_client.dart';

class LearningLoopStore extends ChangeNotifier {
  LearningLoopStore({PiSidecarClient? sidecarClient})
    : _sidecarClient = sidecarClient;

  final PiSidecarClient? _sidecarClient;
  final Map<String, List<String>> _rulesByProject = {};
  final Set<String> _loadedProjects = {};
  final Map<String, List<PiLearningSample>> _pendingSamplesByProject = {};
  bool _isDistilling = false;

  bool get isDistilling => _isDistilling;

  List<String> rulesForProject(String projectId) =>
      List.unmodifiable(_rulesByProject[projectId] ?? const []);

  bool isProjectLoaded(String projectId) => _loadedProjects.contains(projectId);

  List<PiLearningSample> pendingSamplesForProject(String projectId) =>
      List.unmodifiable(_pendingSamplesByProject[projectId] ?? const []);

  Future<List<String>> loadRules(String projectId) async {
    final client = _sidecarClient;
    if (projectId.isEmpty || client == null || !client.isSupported) {
      return rulesForProject(projectId);
    }
    final loaded = await client.getRules(projectId);
    _rulesByProject[projectId] = List<String>.from(loaded);
    _loadedProjects.add(projectId);
    notifyListeners();
    return rulesForProject(projectId);
  }

  void setRules(String projectId, List<String> rules) {
    _rulesByProject[projectId] = List<String>.from(rules);
    _loadedProjects.add(projectId);
    notifyListeners();
  }

  Future<void> addManualRule(String projectId, String rule) async {
    final trimmed = rule.trim();
    if (trimmed.isEmpty) return;
    final list = List<String>.from(_rulesByProject[projectId] ?? const []);
    if (list.contains(trimmed)) return;
    list.add(trimmed);
    final client = _sidecarClient;
    if (client != null && client.isSupported) {
      final saved = await client.setRules(projectId, list);
      _rulesByProject[projectId] = List<String>.from(saved);
    } else {
      _rulesByProject[projectId] = list;
    }
    _loadedProjects.add(projectId);
    notifyListeners();
  }

  Future<void> removeRule(String projectId, String rule) async {
    final list = List<String>.from(_rulesByProject[projectId] ?? const []);
    if (!list.remove(rule)) return;
    final client = _sidecarClient;
    if (client != null && client.isSupported) {
      final saved = await client.setRules(projectId, list);
      _rulesByProject[projectId] = List<String>.from(saved);
    } else {
      _rulesByProject[projectId] = list;
    }
    _loadedProjects.add(projectId);
    notifyListeners();
  }

  void recordRevisionSamples(
    String projectId,
    Iterable<PiLearningSample> samples,
  ) {
    final list = _pendingSamplesByProject.putIfAbsent(projectId, () => []);
    list.addAll(samples);
    notifyListeners();
  }

  Future<List<String>> distillNow({
    required String projectId,
    PiProviderConfig providerConfig = const PiProviderConfig(),
  }) async {
    final pending = List<PiLearningSample>.from(
      _pendingSamplesByProject[projectId] ?? const [],
    );
    final current = List<String>.from(_rulesByProject[projectId] ?? const []);
    final client = _sidecarClient;
    if (pending.isEmpty || client == null || !client.isSupported) {
      return current;
    }
    if (_isDistilling) return current;
    _isDistilling = true;
    notifyListeners();
    try {
      final updated = await client.runLearningLoop(
        projectId: projectId,
        samples: pending,
        existingRules: current,
        providerConfig: providerConfig,
      );
      _rulesByProject[projectId] = updated;
      _loadedProjects.add(projectId);
      _pendingSamplesByProject[projectId]?.clear();
      return updated;
    } finally {
      _isDistilling = false;
      notifyListeners();
    }
  }
}
