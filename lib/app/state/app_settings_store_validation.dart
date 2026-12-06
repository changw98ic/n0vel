import 'package:flutter/foundation.dart';

import '../llm/app_llm_client.dart';
import 'settings/settings_models.dart';

const int _maxLlmTimeoutMs = 10 * 60 * 1000;

bool get supportsAcpConnection =>
    !kIsWeb &&
    switch (defaultTargetPlatform) {
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => true,
      _ => false,
    };

typedef AppSettingsValidationFailure = ({
  AppSettingsConnectionTestOutcome outcome,
  AppSettingsFeedback feedback,
});

AppSettingsValidationFailure? validateInputs({
  required String baseUrl,
  required String model,
  required String apiKey,
  required AppLlmTimeoutConfig timeout,
  required int maxConcurrentRequests,
  required bool forConnectionTest,
  required bool Function(String) isLocalCompatibleEndpoint,
  required bool Function(String) isSupportedModel,
}) {
  AppSettingsValidationFailure failure(
    AppSettingsConnectionTestOutcome outcome,
    String title,
    String message,
  ) => (
    outcome: outcome,
    feedback: AppSettingsFeedback(
      title: title,
      message: message,
      tone: AppSettingsFeedbackTone.error,
    ),
  );

  final timeouts = [
    ('连接超时', timeout.connectTimeoutMs),
    ('发送超时', timeout.sendTimeoutMs),
    ('接收超时', timeout.receiveTimeoutMs),
    if (timeout.idleTimeoutMs case final idle?) ('空闲超时', idle),
  ];
  for (final (label, value) in timeouts) {
    if (value <= 0) {
      return failure(
        AppSettingsConnectionTestOutcome.timeout,
        '$label必须大于 0',
        '请填写有效的$label时间（ms）。',
      );
    }
  }
  for (final (label, value) in timeouts) {
    if (value > _maxLlmTimeoutMs) {
      return failure(
        AppSettingsConnectionTestOutcome.timeout,
        '$label过长',
        '$label当前为$value ms，超过 10 分钟上限。过长超时会让 API 失败表现为空等，请调低后再保存。',
      );
    }
  }
  if (maxConcurrentRequests <= 0) {
    return failure(
      AppSettingsConnectionTestOutcome.networkError,
      '并发上限必须大于 0',
      '请填写有效的最大并发请求数。',
    );
  }
  final allowsEmptyApiKey = isLocalCompatibleEndpoint(baseUrl);
  if (apiKey.trim().isEmpty && !allowsEmptyApiKey) {
    return failure(
      AppSettingsConnectionTestOutcome.missingApiKey,
      forConnectionTest ? '测试连接前请先填写密钥' : '请先填写密钥',
      forConnectionTest ? '补全密钥后才能发起最小化连接测试。' : '接口地址与模型名称可以保留当前值，但保存前必须补全密钥。',
    );
  }

  final uri = Uri.tryParse(baseUrl.trim());
  final hasValidBaseUrl =
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.hasAuthority;
  if (!hasValidBaseUrl) {
    return failure(
      AppSettingsConnectionTestOutcome.invalidBaseUrl,
      '请输入有效的接口地址',
      forConnectionTest ? '修正接口地址后再测试连接。' : '接口地址需要是完整的 http 或 https 地址。',
    );
  }

  if (model.trim().isEmpty) {
    return failure(
      AppSettingsConnectionTestOutcome.missingModel,
      '请先填写模型名称',
      forConnectionTest ? '填写模型名称后再测试连接。' : '保存配置前需要补全模型名称。',
    );
  }

  if (!isSupportedModel(model) && !allowsEmptyApiKey) {
    return failure(
      AppSettingsConnectionTestOutcome.unsupportedModel,
      '模型不受支持',
      '请改用一键供应商目录中的模型，或使用 OpenAI、Kimi、DeepSeek、MiMo、GLM、Qwen、Doubao、MiniMax、Hunyuan、LongCat 系列模型。',
    );
  }

  return null;
}
