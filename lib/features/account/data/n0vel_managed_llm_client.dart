import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../app/llm/app_llm_client_contract.dart';
import '../../../app/llm/app_llm_client_types.dart';
import '../../../app/llm/app_llm_provider_adapters.dart';
import '../../../app/llm/app_llm_response_decoding.dart';
import 'account_auth_service.dart';
import 'account_session_store.dart';

class N0velManagedLlmClient implements AppLlmClient {
  N0velManagedLlmClient({required this.sessionStore, Dio? dio})
    : _dio = dio ?? Dio();

  final AccountSessionStore sessionStore;
  final Dio _dio;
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
    try {
      final response = await _open(request, request.preferStreaming, cancel);
      final stream = _text(response.data!);
      final String body;
      if (request.preferStreaming) {
        final events = StringBuffer();
        await for (final event in _events(stream)) {
          events.writeln(event.line);
          if (event.text case final text?) request.onPartialText?.call(text);
        }
        body = events.toString();
      } else {
        body = await stream.join();
      }
      final decoded = _decode(body, streaming: request.preferStreaming);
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
    } finally {
      cancel.cancel();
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
      final subscription = _chatStream(request, cancel).listen(
        controller.addSync,
        onError: controller.addErrorSync,
        onDone: () {
          cancel.cancel();
          controller.closeSync();
        },
      );
      controller.onCancel = () {
        cancel.cancel();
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
    await for (final event in _events(_text(response.data!))) {
      if (event.text case final text?) {
        hasText = true;
        request.onPartialText?.call(text);
        yield text;
      }
    }
    if (!hasText) throw _invalidResponse;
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
      await _text(response.data!).drain<void>();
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
        throw AppLlmStreamException(
          failureKind: AppLlmFailureKind.unauthorized,
          statusCode: 401,
          detail: error.message,
        );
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
      await _text(response.data!).join(),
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

  Future<Response<ResponseBody>> _post(
    AppLlmChatRequest request,
    String baseUrl,
    String token,
    bool streaming,
    CancelToken cancel,
  ) async {
    final timeout = request.timeout;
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
              data: _adapter.buildBody(
                model: request.model,
                messages: request.messages,
                stream: streaming,
                maxTokens: request.maxTokens,
              ),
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

  Stream<String> _text(ResponseBody body) =>
      utf8.decoder.bind(body.stream).handleError((Object error) {
        if (error is FormatException) throw _invalidResponse;
        if (error is DioException) {
          throw _failure(AccountAuthException.fromDio(error));
        }
        throw const AppLlmStreamException(
          failureKind: AppLlmFailureKind.network,
          detail: '账号网关连接已中断。',
        );
      });

  Stream<({String line, String? text})> _events(Stream<String> stream) async* {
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
      if (data is! Map<String, Object?> || data.containsKey('error')) {
        throw _invalidResponse;
      }
      final choices = data['choices'];
      final first = choices is List && choices.isNotEmpty
          ? choices.first
          : null;
      final delta = first is Map ? first['delta'] : null;
      final text = delta is Map ? normalizeLlmContent(delta['content']) : null;
      yield (line: line, text: text == null || text.isEmpty ? null : text);
    }
  }

  AppLlmDecodedResponse _decode(String body, {required bool streaming}) {
    final AppLlmDecodedResponse? decoded;
    try {
      decoded = streaming
          ? decodeOpenAiChatStreamBody(body, stripThinking: false)
          : decodeOpenAiChatResponseBody(body);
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
