import 'acp_agent.dart';
import 'dart:async';
import 'dart:io';

import '../app_llm_client_contract.dart';
import '../app_llm_client_types.dart';
import 'acp_json_rpc_codec.dart';
import 'acp_probe_manager_io.dart';
import 'acp_protocol_client.dart';

typedef _AcpTurn = ({AcpJsonObject reply, String? providerModel});

final class AcpLlmClient
    implements AppLlmClient, AppLlmPhysicalDispatchLifecycle {
  AcpLlmClient({AcpAgent agent = AcpAgent.agy, String? customPath})
    : this.withProcessManager(
        AcpProcessManager(agent: agent, customPath: customPath),
      );

  AcpLlmClient.withProcessManager(this._processManager, {String? customPath})
    : _customPath = customPath;

  final AcpProcessManager _processManager;
  final String? _customPath;

  AcpLlmClient forPath(String path) =>
      AcpLlmClient.withProcessManager(_processManager, customPath: path);

  Future<void> shutdownPath(String path) => _processManager.shutdownPath(path);

  @override
  Future<AppLlmChatResult> chat(AppLlmChatRequest request) async {
    final interrupted = Completer<void>();
    final callback = request.onPartialText;
    if (callback == null) return _run(request, interrupted, null);

    final progress = StreamController<String>(
      onCancel: () {
        if (!interrupted.isCompleted) interrupted.complete();
      },
    );
    final delivery = progress.stream.forEach(callback);
    final work = _run(request, interrupted, progress.add).whenComplete(() {
      unawaited(progress.close());
    });
    final results = await Future.wait<Object?>([work, delivery]);
    return results.first as AppLlmChatResult;
  }

  @override
  Stream<String> chatStream(AppLlmChatRequest request) =>
      Stream.multi((stream) {
        final interrupted = Completer<void>();
        var finished = false;
        stream.onCancel = () {
          if (!finished && !interrupted.isCompleted) interrupted.complete();
        };
        unawaited(
          _run(request, interrupted, stream.add)
              .then<void>((result) {
                final failure = result.failureKind;
                if (failure != null) {
                  stream.addError(
                    AppLlmStreamException(
                      failureKind: failure,
                      detail: result.detail,
                    ),
                  );
                }
              }, onError: stream.addError)
              .whenComplete(() {
                finished = true;
                unawaited(stream.close());
              }),
        );
      });

  Future<AppLlmChatResult> _run(
    AppLlmChatRequest request,
    Completer<void> interrupted,
    void Function(String)? onChunk,
  ) async {
    if (!Platform.isMacOS && !Platform.isLinux && !Platform.isWindows) {
      return const AppLlmChatResult.failure(
        failureKind: AppLlmFailureKind.unsupportedPlatform,
        detail: 'ACP 本地连接仅支持桌面系统。',
      );
    }
    validateAppLlmSinglePhysicalDispatchCapability(
      client: this,
      request: request,
    );

    final prompt = [
      '你是小说写作助手。只输出纯文本。禁止调用任何工具，包括读写文件和执行终端命令。',
      for (final message in request.messages)
        '[${message.role}]\n${message.content}',
    ].join('\n\n');
    final idleTimeoutMs = request.timeoutMs >= 30000
        ? (request.timeoutMs < 120000 ? 120000 : request.timeoutMs)
        : request.timeoutMs;
    final idleDuration = Duration(milliseconds: idleTimeoutMs);
    Timer? idleTimer;
    void resetIdleTimer() {
      idleTimer?.cancel();
      if (interrupted.isCompleted) return;
      idleTimer = Timer(idleDuration, () {
        if (!interrupted.isCompleted) interrupted.complete();
      });
    }

    resetIdleTimer();
    final stopwatch = Stopwatch()..start();
    final text = StringBuffer();
    final work = _processManager.withConnection((connection) {
      return _turn(
        connection,
        request.model.isEmpty ? null : request.model,
        prompt,
        interrupted,
        (chunk) {
          if (!interrupted.isCompleted) {
            resetIdleTimer();
            text.write(chunk);
            onChunk?.call(chunk);
          }
        },
      );
    }, customPath: _customPath);

    try {
      final turn = await Future.any<_AcpTurn?>([
        work,
        interrupted.future.then((_) => null),
      ]);
      if (turn == null) {
        return AppLlmChatResult.failure(
          failureKind: AppLlmFailureKind.timeout,
          detail: 'ACP 连续 $idleTimeoutMs 毫秒未收到返回内容。',
        );
      }
      return _result(turn, text.toString(), stopwatch.elapsedMilliseconds);
    } on AcpRpcError catch (error) {
      return AppLlmChatResult.failure(
        failureKind: error.requiresLogin
            ? AppLlmFailureKind.unauthorized
            : AppLlmFailureKind.server,
        detail: error.requiresLogin
            ? '${_processManager.agent.loginGuidance}。$error'
            : error.toString(),
      );
    } on AcpInvalidResponse catch (error) {
      return AppLlmChatResult.failure(
        failureKind: AppLlmFailureKind.invalidResponse,
        detail: error.detail,
      );
    } on AcpTransportFailure catch (error) {
      return AppLlmChatResult.failure(
        failureKind: AppLlmFailureKind.network,
        detail: error.detail,
      );
    } on IOException catch (error) {
      return AppLlmChatResult.failure(
        failureKind: AppLlmFailureKind.network,
        detail: '无法使用 ACP：$error',
      );
    } finally {
      idleTimer?.cancel();
    }
  }

  Future<_AcpTurn?> _turn(
    AcpConnection connection,
    String? model,
    String prompt,
    Completer<void> interrupted,
    void Function(String) onChunk,
  ) async {
    if (interrupted.isCompleted) return null;
    final protocol = connection.protocol;
    String? activeSession;

    Future<_AcpTurn?> dispatch() async {
      final initialized = await protocol.initialize();
      if (interrupted.isCompleted) return null;
      if (acpAuthenticationStatus(initialized) == false) {
        await connection.close();
        throw const AcpRpcError(-32000, 'Authentication required');
      }

      final session = await protocol.newSession(
        connection.cwd,
        model: _processManager.agent == AcpAgent.agy ? model : null,
      );
      final id = session['sessionId'] as String;
      if (interrupted.isCompleted) return null;
      final config = acpModelConfig(session);
      final currentModel =
          config?.current ??
          switch (session['models']) {
            {'currentModelId': final String currentModel} => currentModel,
            _ => null,
          };
      final changeModel =
          model != null &&
          model != currentModel &&
          (currentModel != null || _processManager.agent != AcpAgent.agy);
      if (changeModel) {
        await protocol.setModel(id, model, configId: config?.id);
        if (interrupted.isCompleted) return null;
      }
      activeSession = id;
      final turn = protocol.prompt(id, prompt);
      final streamed = turn.chunks.forEach(onChunk);
      final results = await Future.wait<Object?>([turn.result, streamed]);
      return (
        reply: results.first as AcpJsonObject,
        providerModel: changeModel ? null : currentModel,
      );
    }

    final work = dispatch();
    final result = await Future.any<_AcpTurn?>([
      work,
      interrupted.future.then((_) => null),
    ]);
    if (interrupted.isCompleted) {
      try {
        if (activeSession case final id?) protocol.cancelSession(id);
        await work.timeout(
          acpShutdownGrace,
          onTimeout: () async {
            await connection.close();
            return null;
          },
        );
      } catch (_) {
        await connection.close();
      }
    }
    return result;
  }

  AppLlmChatResult _result(_AcpTurn turn, String text, int latencyMs) {
    if (_processManager.agent == AcpAgent.codex) {
      if (turn.reply['_meta'] case {
        'jetbrains': {
          'air': {
            'version': 1,
            'sessionFailure': {
              'severity': 'error',
              'title': final String title,
            },
          },
        },
      }) {
        return AppLlmChatResult.failure(
          failureKind: AppLlmFailureKind.server,
          detail: title,
        );
      }
    }
    switch (turn.reply['stopReason']) {
      case 'end_turn':
        if (text.trim().isEmpty) {
          throw const AcpInvalidResponse('ACP 结束了请求但未返回正文');
        }
      case 'max_tokens' || 'max_turn_requests':
        break;
      case 'cancelled':
        return const AppLlmChatResult.failure(
          failureKind: AppLlmFailureKind.server,
          detail: 'ACP 取消了这次写作请求。',
        );
      case 'refusal':
        return const AppLlmChatResult.failure(
          failureKind: AppLlmFailureKind.server,
          detail: 'ACP 拒绝了这次写作请求。',
        );
      default:
        throw const AcpInvalidResponse('ACP 返回了无效的结束原因');
    }
    final usage = turn.reply['usage'];
    if (usage != null && usage is! AcpJsonObject) {
      throw const AcpInvalidResponse('ACP 返回了无效的用量数据');
    }
    final counts = usage as AcpJsonObject?;
    return AppLlmChatResult.success(
      text: text,
      latencyMs: latencyMs,
      providerModel: turn.providerModel,
      promptTokens: _tokenCount(counts, 'inputTokens'),
      completionTokens: _tokenCount(counts, 'outputTokens'),
      totalTokens: _tokenCount(counts, 'totalTokens'),
      tokenUsage: counts,
    );
  }

  int? _tokenCount(AcpJsonObject? counts, String key) {
    final value = counts?[key];
    if (value == null || value is int) return value as int?;
    throw AcpInvalidResponse('ACP 返回了无效的 $key');
  }

  @override
  Future<void> shutdownPhysicalDispatches() => _processManager.shutdown();
}
