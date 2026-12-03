import 'package:flutter/foundation.dart';

import 'pi_sidecar_client.dart';

class LearningLoopStore extends ChangeNotifier {
  LearningLoopStore({PiSidecarClient? sidecarClient})
    : _sidecarClient = sidecarClient;

  final PiSidecarClient? _sidecarClient;
  final Map<String, List<String>> _rulesByProject = {};
  final Map<String, List<PiLearningSample>> _pendingSamplesByProject = {};
  bool _isDistilling = false;

  bool get isDistilling => _isDistilling;

  List<String> rulesForProject(String projectId) =>
      List.unmodifiable(_rulesByProject[projectId] ?? const []);

  List<PiLearningSample> pendingSamplesForProject(String projectId) =>
      List.unmodifiable(_pendingSamplesByProject[projectId] ?? const []);

  void setRules(String projectId, List<String> rules) {
    _rulesByProject[projectId] = List<String>.from(rules);
    notifyListeners();
  }

  void addManualRule(String projectId, String rule) {
    final trimmed = rule.trim();
    if (trimmed.isEmpty) return;
    final list = _rulesByProject.putIfAbsent(projectId, () => []);
    if (!list.contains(trimmed)) {
      list.add(trimmed);
      notifyListeners();
    }
  }

  void removeRule(String projectId, String rule) {
    final list = _rulesByProject[projectId];
    if (list == null) return;
    if (list.remove(rule)) {
      notifyListeners();
    }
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
      _pendingSamplesByProject[projectId]?.clear();
      return updated;
    } finally {
      _isDistilling = false;
      notifyListeners();
    }
  }
}
