import '../../../app/state/app_workspace_store.dart';
import 'generation_pipeline_config.dart';
import 'style_reference_config.dart';

GenerationPipelineConfig generationPipelineConfigFromWorkspace(
  AppWorkspaceStore workspaceStore,
) {
  final profile = workspaceStore.selectedStyleProfile;
  final config = profile == null
      ? const StyleReferenceConfig.disabled()
      : StyleReferenceConfig.fromProfile(
          intensity: workspaceStore.styleIntensity,
          profileId: profile.id,
          profileName: profile.name,
          profileSource: profile.source,
          profileJson: profile.jsonData,
        );
  return GenerationPipelineConfig(
    enableWritingReference: config.allowWritingReferenceRetrieval,
    styleReferenceConfig: config,
  );
}
