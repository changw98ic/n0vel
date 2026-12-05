import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

QueryExecutor openAppDatabaseConnection() {
  return LazyDatabase(() async {
    final sqlite3Uri = Uri.base.resolve('sqlite3.wasm');
    final driftWorkerUri = Uri.base.resolve('drift_worker.dart.js');
    final result = await WasmDatabase.open(
      databaseName: 'writing_assistant_db',
      sqlite3Uri: sqlite3Uri,
      driftWorkerUri: driftWorkerUri,
    );

    if (result.missingFeatures.isNotEmpty) {
      print(
        'Using ${result.chosenImplementation} for web database due to missing '
        'browser features: ${result.missingFeatures}',
      );
    }

    return result.resolvedExecutor;
  });
}
