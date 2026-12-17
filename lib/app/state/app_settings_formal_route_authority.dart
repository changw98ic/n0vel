/// One-shot proof that AppSettingsStore matched the caller's private route
/// lease against current settings and the complete committed intent.
abstract interface class AppSettingsFormalRouteAuthority {
  bool consumeFor({
    required Object routeIdentity,
    required Map<String, Object?> formalDispatchIntent,
  });
}
