import 'dart:math';

const defaultAccountGatewayBaseUrl = String.fromEnvironment(
  'NOVEL_ACCOUNT_GATEWAY_URL',
  defaultValue: 'https://api.n0vel.app',
);

String? tryNormalizeAccountGatewayBaseUrl(
  String url, {
  bool allowHttpLoopback = false,
}) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  const loopbackHosts = {'localhost', '127.0.0.1', '::1'};
  if (uri.scheme != 'https' &&
      !(allowHttpLoopback &&
          uri.scheme == 'http' &&
          loopbackHosts.contains(uri.host))) {
    return null;
  }
  return uri.toString().replaceFirst(RegExp(r'/+$'), '');
}

enum AccountAuthStatus { signedOut, signingIn, signedIn, quotaExhausted }

class N0velUserProfile {
  const N0velUserProfile({
    required this.id,
    required this.email,
    required this.tier,
  });

  factory N0velUserProfile.fromJson(Map<String, Object?> json) {
    if (json case {
      'id': final String id,
      'email': final String email,
      'tier': final String tier,
    }) {
      return N0velUserProfile(id: id, email: email, tier: tier);
    }
    throw const FormatException('账号资料格式无效。');
  }

  final String id;
  final String email;
  final String tier;

  Map<String, Object?> toJson() => {'id': id, 'email': email, 'tier': tier};

  @override
  bool operator ==(Object other) =>
      other is N0velUserProfile &&
      other.id == id &&
      other.email == email &&
      other.tier == tier;

  @override
  int get hashCode => Object.hash(id, email, tier);
}

class AccountAuthTokens {
  const AccountAuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAtMs,
  });

  factory AccountAuthTokens.fromJson(Map<String, Object?> json) {
    if (json case {
      'accessToken': final String accessToken,
      'refreshToken': final String refreshToken,
      'expiresAtMs': final int expiresAtMs,
    }) {
      if (accessToken.isNotEmpty && refreshToken.isNotEmpty) {
        return AccountAuthTokens(
          accessToken: accessToken,
          refreshToken: refreshToken,
          expiresAtMs: expiresAtMs,
        );
      }
    }
    throw const FormatException('账号令牌格式无效。');
  }

  final String accessToken;
  final String refreshToken;
  final int expiresAtMs;

  bool isExpiredAt(int nowMs) => nowMs >= expiresAtMs;

  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAtMs': expiresAtMs,
  };

  @override
  bool operator ==(Object other) =>
      other is AccountAuthTokens &&
      other.accessToken == accessToken &&
      other.refreshToken == refreshToken &&
      other.expiresAtMs == expiresAtMs;

  @override
  int get hashCode => Object.hash(accessToken, refreshToken, expiresAtMs);
}

class FreeQuotaSnapshot {
  FreeQuotaSnapshot({
    required this.plan,
    required this.dailyLimit,
    required this.dailyUsed,
    required this.remainingTokens,
    required this.resetsAtIso,
    required Iterable<String> allowedModels,
  }) : allowedModels = List.unmodifiable(allowedModels);

  factory FreeQuotaSnapshot.fromJson(Map<String, Object?> json) {
    if (json case {
      'plan': final String plan,
      'dailyLimit': final int dailyLimit,
      'dailyUsed': final int dailyUsed,
      'remainingTokens': final int remainingTokens,
      'resetsAtIso': final String resetsAtIso,
      'allowedModels': final List<Object?> allowedModels,
    }) {
      if (allowedModels.every((model) => model is String)) {
        return FreeQuotaSnapshot(
          plan: plan,
          dailyLimit: dailyLimit,
          dailyUsed: dailyUsed,
          remainingTokens: remainingTokens,
          resetsAtIso: resetsAtIso,
          allowedModels: allowedModels.cast<String>(),
        );
      }
    }
    throw const FormatException('免费额度格式无效。');
  }

  final String plan;
  final int dailyLimit;
  final int dailyUsed;
  final int remainingTokens;
  final String resetsAtIso;
  final List<String> allowedModels;

  int get remainingRequests => max(0, dailyLimit - dailyUsed);

  bool get isExhausted => remainingRequests == 0 || remainingTokens <= 0;

  Map<String, Object?> toJson() => {
    'plan': plan,
    'dailyLimit': dailyLimit,
    'dailyUsed': dailyUsed,
    'remainingTokens': remainingTokens,
    'resetsAtIso': resetsAtIso,
    'allowedModels': allowedModels,
  };

  @override
  bool operator ==(Object other) =>
      other is FreeQuotaSnapshot &&
      other.plan == plan &&
      other.dailyLimit == dailyLimit &&
      other.dailyUsed == dailyUsed &&
      other.remainingTokens == remainingTokens &&
      other.resetsAtIso == resetsAtIso &&
      _listEquals(other.allowedModels, allowedModels);

  @override
  int get hashCode => Object.hash(
    plan,
    dailyLimit,
    dailyUsed,
    remainingTokens,
    resetsAtIso,
    Object.hashAll(allowedModels),
  );
}

class AccountSessionSnapshot {
  const AccountSessionSnapshot({
    required this.status,
    required this.gatewayBaseUrl,
    this.user,
    this.quota,
    this.lastError,
    this.quotaResetsAtIso,
  });

  factory AccountSessionSnapshot.fromJson(Map<String, Object?> json) {
    final status = AccountAuthStatus.values.asNameMap()[json['status']];
    if (status == null) throw const FormatException('账号会话状态无效。');
    final user = switch (json['user']) {
      null => null,
      final Map<String, Object?> user => N0velUserProfile.fromJson(user),
      _ => throw const FormatException('账号资料格式无效。'),
    };
    if (user == null &&
        (status == AccountAuthStatus.signedIn ||
            status == AccountAuthStatus.quotaExhausted)) {
      throw const FormatException('已登录的账号会话缺少账号资料。');
    }
    return AccountSessionSnapshot(
      status: status,
      gatewayBaseUrl: json['gatewayBaseUrl'] as String,
      user: user,
      quota: switch (json['quota']) {
        null => null,
        final Map<String, Object?> quota => FreeQuotaSnapshot.fromJson(quota),
        _ => throw const FormatException('免费额度格式无效。'),
      },
      lastError: json['lastError'] as String?,
      quotaResetsAtIso: json['quotaResetsAtIso'] as String?,
    );
  }

  final AccountAuthStatus status;
  final String gatewayBaseUrl;
  final N0velUserProfile? user;
  final FreeQuotaSnapshot? quota;
  final String? lastError;
  final String? quotaResetsAtIso;

  Map<String, Object?> toJson() => {
    'status': status.name,
    'gatewayBaseUrl': gatewayBaseUrl,
    'user': user?.toJson(),
    'quota': quota?.toJson(),
    'lastError': lastError,
    'quotaResetsAtIso': quotaResetsAtIso,
  };

  @override
  bool operator ==(Object other) =>
      other is AccountSessionSnapshot &&
      other.status == status &&
      other.gatewayBaseUrl == gatewayBaseUrl &&
      other.user == user &&
      other.quota == quota &&
      other.lastError == lastError &&
      other.quotaResetsAtIso == quotaResetsAtIso;

  @override
  int get hashCode => Object.hash(
    status,
    gatewayBaseUrl,
    user,
    quota,
    lastError,
    quotaResetsAtIso,
  );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
