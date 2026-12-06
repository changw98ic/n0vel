import 'singleton_storage.dart';
import 'app_workspace_storage_stub.dart'
    if (dart.library.io) 'app_workspace_storage_io.dart';

abstract class AppWorkspaceStorage extends SingletonStorage {
  Future<void> deleteProject(String projectId, Map<String, Object?> workspace);
}

class InMemoryAppWorkspaceStorage extends InMemorySingletonStorage
    implements AppWorkspaceStorage {
  @override
  Future<void> deleteProject(
    String projectId,
    Map<String, Object?> workspace,
  ) => save(workspace);
}

AppWorkspaceStorage createDefaultAppWorkspaceStorage() =>
    createAppWorkspaceStorage();
