import 'dart:async';

class ImportExportProgress {
  const ImportExportProgress({required this.message, this.fraction});

  final String message;

  /// 0 到 1 的完成比例；为空表示当前阶段无法估算比例。
  final double? fraction;
}

typedef ImportExportProgressCallback =
    FutureOr<void> Function(ImportExportProgress progress);

Future<void> reportImportExportProgress(
  ImportExportProgressCallback? onProgress,
  String message, {
  double? fraction,
}) async {
  if (onProgress == null) return;
  await onProgress(ImportExportProgress(message: message, fraction: fraction));
}
