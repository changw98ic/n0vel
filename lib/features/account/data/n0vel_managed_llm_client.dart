import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../app/llm/app_llm_client_contract.dart';
import '../../../app/llm/app_llm_client_types.dart';
import '../../../app/llm/app_llm_provider_adapters.dart';
import '../../../app/llm/app_llm_response_decoding.dart';
import 'account_auth_service.dart';
import 'account_session_store.dart';

class N0velManagedLlmClient
    implements AppLlmClient, AppLlmPhysicalDispatchLifecycle {
  N0velManagedLlmClient({required this.sessionStore, Dio? dio})
    : _dio = dio ?? Dio(),
      _ownsDio = dio == null;

  final AccountSessionStore sessionStore;
  final Dio _dio;
  final bool _ownsDio;
  final _activeRequests = <CancelToken>{};
  final _adapter = OpenAiCompatibleAdapter();

  static const _signInRequired = AppLlmStreamException(
    failureKind: AppLlmFailureKind.unauthorized,
    detail: '请先登录 n0vel 账号以使用免费 AI 额度。',
  );

  @override
  Future<AppLlmChatResult> chat(AppLlmChatRequest request) async {
    validateAppLlmSinglePhysicalDispatchCapability(
      client: this,
      request: request,
    );
    final timer = Stopwatch()..start();
    final cancel = CancelToken();
    _activeRequests.add(cancel);
    try {
      final response = await _open(request, request.preferStreaming, cancel);
      final decoded = request.preferStreaming
          ? await _decodeStream(response.data!, request)
          : _decode(await _text(response.data!).join());
      if (!request.preferStreaming) request.onPartialText?.call(decoded.text);
      return AppLlmChatResult.success(
        text: decoded.text,
        latencyMs: timer.elapsedMilliseconds,
        promptTokens: decoded.promptTokens,
        completionTokens: decoded.completionTokens,
        totalTokens: decoded.totalTokens,
        providerModel: decoded.providerModel,
        providerResponseId: decoded.providerResponseId,
      );
    } on AppLlmStreamException catch (error) {
      return AppLlmChatResult.failure(
        failureKind: error.failureKind,
        statusCode: error.statusCode,
        detail: error.detail,
      );
    } on Exception catch (error) {
      return AppLlmChatResult.failure(
        failureKind: AppLlmFailureKind.server,
        detail: '账号网关请求未能完成（${error.runtimeType}）。',
      );
    } finally {
      _finishRequest(cancel);
    }
  }

  @override
  Stream<String> chatStream(AppLlmChatRequest request) {
    validateAppLlmSinglePhysicalDispatchCapability(
      client: this,
      request: request,
    );
    return Stream.multi((controller) {
      final cancel = CancelToken();
      _activeRequests.add(cancel);
      final subscription = _chatStream(request, cancel).listen(
        controller.addSync,
        onError: controller.addErrorSync,
        onDone: () {
          _finishRequest(cancel);
          controller.closeSync();
        },
      );
      controller.onPause = subscription.pause;
      controller.onResume = subscription.resume;
      controller.onCancel = () {
        _finishRequest(cancel);
        return subscription.cancel();
      };
    });
  }

  Stream<String> _chatStream(
    AppLlmChatRequest request,
    CancelToken cancel,
  ) async* {
    final response = await _open(request, true, cancel);
    var hasText = false;
    await for (final event in _events(response.data!, request.timeout)) {
      if (_chunkText(event) case final text?) {
        if (text.trim().isNotEmpty) hasText = true;
        request.onPartialText?.call(text);
        yield text;
      }
    }
    if (!hasText) throw _invalidResponse;
  }

  void _finishRequest(CancelToken cancel) {
    if (_activeRequests.remove(cancel)) cancel.cancel();
  }

  @override
  Future<void> shutdownPhysicalDispatches() async {
    for (final cancel in _activeRequests.toList()) {
      _finishRequest(cancel);
    }
    if (_ownsDio) _dio.close(force: true);
  }

  Future<Response<ResponseBody>> _open(
    AppLlmChatRequest request,
    bool streaming,
    CancelToken cancel,
  ) async {
    await sessionStore.ready;
    final baseUrl = sessionStore.snapshot.gatewayBaseUrl;
    final revision = sessionStore.sessionRevision;
    final String? token;
    try {
      token = await sessionStore.ensureValidAccessToken();
    } on AccountAuthException catch (error) {
      throw _failure(error);
    }
    if (token == null || revision != sessionStore.sessionRevision) {
      throw _signInRequired;
    }
    var response = await _post(request, baseUrl, token, streaming, cancel);
    if (response.statusCode == 401) {
      await _discardUnauthorizedBody(response.data!, request.timeout);
      if (cancel.cancelError case final error?) {
        throw _failure(AccountAuthException.fromDio(error));
      }
      final String? refreshed;
      try {
        refreshed = await sessionStore.refreshAccessToken(
          rejectedAccessToken: token,
          sessionRevision: revision,
        );
      } on AccountAuthException catch (error) {
        throw _failure(error);
      }
      if (refreshed == null || revision != sessionStore.sessionRevision) {
        throw _signInRequired;
      }
      response = await _post(request, baseUrl, refreshed, streaming, cancel);
    }

    final status = response.statusCode!;
    if (status >= 200 && status < 300) return response;
    final error = AccountAuthException.fromHttp(
      status,
      await _text(response.data!, allowMalformed: true).join(),
    );
    if ((status == 402 || status == 429) && error.code == 'quota_exceeded') {
      await sessionStore.markQuotaExhausted(
        error.resetsAtIso,
        sessionRevision: revision,
      );
      throw AppLlmStreamException(
        failureKind: AppLlmFailureKind.rateLimited,
        statusCode: status,
        detail: '免费 AI 额度已用完，可切换 AGY ACP 或配置自有 API Key。',
      );
    }
    throw _failure(error);
  }

  Future<void> _discardUnauthorizedBody(
    ResponseBody body,
    AppLlmTimeoutConfig timeout,
  ) async {
    try {
      await body.stream
          .timeout(Duration(milliseconds: timeout.receiveTimeoutMs))
          .drain<void>();
    } catch (_) {}
  }

  Future<Response<ResponseBody>> _post(
    AppLlmChatRequest request,
    String baseUrl,
    String token,
    bool streaming,
    CancelToken cancel,
  ) async {
    final timeout = request.timeout;
    final model = request.model.trim();
    final body = _adapter.buildBody(
      model: model,
      messages: request.messages,
      stream: streaming,
      maxTokens: request.maxTokens,
    );
    if (model.isEmpty) body.remove('model');
    final options =
        Options(
              method: 'POST',
              headers: _adapter.buildHeaders(token),
              responseType: ResponseType.stream,
              followRedirects: false,
              validateStatus: (_) => true,
              sendTimeout: Duration(milliseconds: timeout.sendTimeoutMs),
              receiveTimeout: Duration(
                milliseconds: streaming
                    ? timeout.effectiveIdleTimeoutMs
                    : timeout.receiveTimeoutMs,
              ),
            )
            .compose(
              _dio.options,
              '$baseUrl/v1/ai/${_adapter.endpointPath}',
              data: body,
              cancelToken: cancel,
            )
            .copyWith(
              connectTimeout: Duration(milliseconds: timeout.connectTimeoutMs),
            );
    try {
      return await _dio.fetch<ResponseBody>(options);
    } on DioException catch (error) {
      throw _failure(AccountAuthException.fromDio(error));
    }
  }

  Stream<String> _text(ResponseBody body, {bool allowMalformed = false}) =>
      Utf8Decoder(allowMalformed: allowMalformed).bind(body.stream).handleError(
        (Object error) {
          if (error is FormatException) throw _invalidResponse;
          if (error is DioException) {
            throw _failure(AccountAuthException.fromDio(error));
          }
          throw const AppLlmStreamException(
            failureKind: AppLlmFailureKind.network,
            detail: '账号网关连接已中断。',
          );
        },
      );

  Stream<Map<String, Object?>> _events(
    ResponseBody body,
    AppLlmTimeoutConfig timeout,
  ) async* {
    final stream = _text(body).timeout(
      Duration(milliseconds: timeout.effectiveIdleTimeoutMs),
      onTimeout: (sink) {
        sink.addError(
          const AppLlmStreamException(
            failureKind: AppLlmFailureKind.timeout,
            detail: '等待账号网关继续返回 AI 回复超时。',
          ),
        );
        sink.close();
      },
    );
    await for (final rawLine in stream.transform(const LineSplitter())) {
      final line = rawLine.trimLeft();
      if (!line.startsWith('data:')) continue;
      final payload = line.substring('data:'.length).trim();
      if (payload == '[DONE]') return;
      if (payload.isEmpty) continue;
      final Object? data;
      try {
        data = jsonDecode(payload);
      } on FormatException {
        throw _invalidResponse;
      }
      if (data is! Map<String, Object?> || data['error'] != null) {
        throw _invalidResponse;
      }
      yield data;
    }
  }

  String? _chunkText(Map<String, Object?> data) {
    final choices = data['choices'];
    final first = choices is List && choices.isNotEmpty ? choices.first : null;
    final delta = first is Map ? first['delta'] : null;
    final text = delta is Map ? normalizeLlmContent(delta['content']) : null;
    return text == null || text.isEmpty ? null : text;
  }

  Future<AppLlmDecodedResponse> _decodeStream(
    ResponseBody body,
    AppLlmChatRequest request,
  ) async {
    final text = StringBuffer();
    String? model;
    String? id;
    int? promptTokens;
    int? completionTokens;
    int? totalTokens;
    await for (final event in _events(body, request.timeout)) {
      if (_chunkText(event) case final chunk?) {
        text.write(chunk);
        request.onPartialText?.call(chunk);
      }
      model = _nonEmptyString(event['model']) ?? model;
      id = _nonEmptyString(event['id']) ?? id;
      if (event['usage'] case final Map usage) {
        promptTokens = _tokenCount(usage['prompt_tokens']) ?? promptTokens;
        completionTokens =
            _tokenCount(usage['completion_tokens']) ?? completionTokens;
        totalTokens = _tokenCount(usage['total_tokens']) ?? totalTokens;
      }
    }
    final result = text.toString().trim();
    if (result.isEmpty) throw _invalidResponse;
    return AppLlmDecodedResponse(
      text: result,
      providerModel: model,
      providerResponseId: id,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      totalTokens: totalTokens,
    );
  }

  String? _nonEmptyString(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  int? _tokenCount(Object? value) => switch (value) {
    final int count => count,
    final double count => count.toInt(),
    final String count => int.tryParse(count),
    _ => null,
  };

  AppLlmDecodedResponse _decode(String body) {
    final AppLlmDecodedResponse? decoded;
    try {
      decoded = decodeOpenAiChatResponseBody(body);
    } on FormatException {
      throw _invalidResponse;
    }
    return decoded ?? (throw _invalidResponse);
  }

  static const _invalidResponse = AppLlmStreamException(
    failureKind: AppLlmFailureKind.invalidResponse,
    detail: '账号网关返回了无效的 AI 回复。',
  );

  AppLlmStreamException _failure(AccountAuthException error) =>
      AppLlmStreamException(
        failureKind: switch ((error.statusCode, error.code)) {
          (401 || 403, _) => AppLlmFailureKind.unauthorized,
          (429, _) => AppLlmFailureKind.rateLimited,
          (_, 'timeout') => AppLlmFailureKind.timeout,
          (_, 'network_error') => AppLlmFailureKind.network,
          (_, 'invalid_response') => AppLlmFailureKind.invalidResponse,
          _ => AppLlmFailureKind.server,
        },
        statusCode: error.statusCode,
        detail: error.message,
      );
}
