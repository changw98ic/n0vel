import '../llm/app_llm_canonical_hash.dart';

enum VersionSnapshotKind {
  manual('manual'),
  auto('auto'),
  preAiBatch('pre_ai_batch'),
  aiCommit('ai_commit'),
  restore('restore');

  const VersionSnapshotKind(this.wireValue);

  final String wireValue;

  static VersionSnapshotKind fromWireValue(Object? value) =>
      values.firstWhere((kind) => kind.wireValue == value, orElse: () => auto);
}

class VersionEntry {
  const VersionEntry({
    required this.label,
    required this.content,
    this.createdAtMs = 0,
    this.kind = VersionSnapshotKind.auto,
    String? contentHash,
  }) : _contentHash = contentHash;

  final String label;
  final String content;
  final int createdAtMs;
  final VersionSnapshotKind kind;
  final String? _contentHash;

  String get contentHash => switch (_contentHash) {
    null || '' => hashContent(content),
    final hash => hash,
  };

  static String hashContent(String content) =>
      AppLlmCanonicalHash.domainHash('workbench.version.content.v1', content);

  Map<String, Object?> toJson() {
    return {
      'label': label,
      'content': content,
      'createdAtMs': createdAtMs,
      'kind': kind.wireValue,
      'contentHash': contentHash,
    };
  }

  static VersionEntry fromJson(Map<Object?, Object?> json) {
    final label = json['label']?.toString().trim() ?? '';
    final content = json['content']?.toString() ?? '';
    final hash = json['contentHash'];
    return VersionEntry(
      label: label.isEmpty ? '自动保存版本' : label,
      content: content,
      createdAtMs: json['createdAtMs'] as int? ?? 0,
      kind: VersionSnapshotKind.fromWireValue(json['kind']),
      contentHash: hash is String && hash.isNotEmpty
          ? hash
          : hashContent(content),
    );
  }
}
