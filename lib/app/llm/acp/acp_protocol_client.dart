import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'acp_agent.dart';
import 'acp_json_rpc_codec.dart';

typedef AcpModelConfig = ({String id, String current, List<String> models});

AcpModelConfig? acpModelConfig(AcpJsonObject reply) {
  final configs = reply['configOptions'];
  if (configs == null) return null;
  if (configs is! List) throw const AcpInvalidResponse('ACP 配置选项格式无效');
  for (final option in configs) {
    if (option case {'type': 'select', 'category': 'model'}) {
      if (option case {
        'id': final String id,
        'currentValue': final String current,
        'options': final List options,
      }) {
        final models = <String>[];
        for (final entry in options) {
          final values = switch (entry) {
            {'options': final List grouped} => grouped,
            _ => [entry],
          };
          for (final item in values) {
            if (item case {'value': final String value}) {
              models.add(value);
            } else {
              throw const AcpInvalidResponse('ACP 模型选项缺少标识');
            }
          }
        }
        return (id: id, current: current, models: models);
      }
      throw const AcpInvalidResponse('ACP 模型配置无效');
    }
  }
  return null;
}

bool? acpAuthenticationStatus(AcpJsonObject reply) => switch (reply) {
  {'authStatus': final bool authenticated} => authenticated,
  {'authStatus': {'authenticated': final bool authenticated}} => authenticated,
  {'authStatus': 'authenticated' || 'not_required'} => true,
  {'authStatus': 'unauthenticated' || 'login_required'} => false,
  _ => null,
};

final class AcpRpcError implements Exception {
  const AcpRpcError(this.code, this.message);

  final int code;
  final String message;

  bool get requiresLogin =>
      code == -32000 ||
      code == 401 ||
      RegExp(
        r'unauthenticated|unauthorized|authentication[ _-]+required|'
        r'login[ _-]+required|not logged in|please (?:log|sign) in',
        caseSensitive: false,
      ).hasMatch(message);

  @override
  String toString() => 'JSON-RPC $code: $message';
}

final class AcpInvalidResponse implements Exception {
  const AcpInvalidResponse(this.detail);

  final String detail;
}

final class AcpTransportFailure implements Exception {
  const AcpTransportFailure(this.detail);

  final String detail;
}

typedef AcpPrompt = ({Stream<String> chunks, Future<AcpJsonObject> result});

final class AcpProtocolClient {
  AcpProtocolClient(Process process, this.agent) : _input = process.stdin {
    _stdout = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .where((line) => line.trim().isNotEmpty)
        .map(AcpJsonRpcCodec.decode)
        .listen(
          _receive,
          onError: _receiveError,
          onDone: () => _disconnect(const AcpTransportFailure('ACP 已关闭输出')),
        );
    _stderr = process.stderr.listen((_) {}, onError: _receiveError);
    unawaited(_input.done.then<void>((_) {}, onError: _receiveError));
  }

  final AcpAgent agent;
  final IOSink _input;
  late final StreamSubscription<AcpJsonObject> _stdout;
  late final StreamSubscription<List<int>> _stderr;
  final _pending = <int, Completer<Object?>>{};
  final _prompts = <String, StreamController<String>>{};
  final _disconnected = Completer<void>();
  Object? _failure;
  Future<AcpJsonObject>? _initialization;
  int _nextId = 0;

  Future<void> get disconnected => _disconnected.future;

  Future<AcpJsonObject> initialize() => _initialization ??= _initialize();

  Future<AcpJsonObject> _initialize() async {
    try {
      final reply = await _requestObject('initialize', {
        'protocolVersion': 1,
        'clientInfo': {'name': 'n0vel', 'version': '1.0.0'},
        'clientCapabilities': {
          if (agent == AcpAgent.codex)
            '_meta': {
              'jetbrains': {
                'air': {
                  'version': 1,
                  'capabilities': ['sessionFailure'],
                },
              },
            },
        },
      });
      if (reply['protocolVersion'] != 1) {
        throw const AcpInvalidResponse('ACP 服务未确认协议版本 1');
      }
      return reply;
    } on Exception catch (error) {
      _disconnect(error);
      rethrow;
    }
  }

  Future<AcpJsonObject> newSession(String cwd, {String? model}) async {
    final reply = await _requestObject('session/new', {
      'cwd': cwd,
      'mcpServers': <Object?>[],
      'model': ?model,
    });
    if (reply['sessionId'] is! String) {
      throw const AcpInvalidResponse('ACP 会话响应缺少 sessionId');
    }
    return reply;
  }

  Future<void> setModel(
    String sessionId,
    String model, {
    String? configId,
  }) async {
    if (configId != null) {
      await _requestObject('session/set_config_option', {
        'sessionId': sessionId,
        'configId': configId,
        'value': model,
      });
      return;
    }
    await _requestObject('session/set_model', {
      'sessionId': sessionId,
      'modelId': model,
    });
  }

  AcpPrompt prompt(String sessionId, String text) {
    final chunks = StreamController<String>();
    _prompts[sessionId] = chunks;
    final result =
        _requestObject('session/prompt', {
          'sessionId': sessionId,
          'prompt': [
            {'type': 'text', 'text': text},
          ],
        }).whenComplete(() {
          _prompts.remove(sessionId);
          unawaited(chunks.close());
        });
    return (chunks: chunks.stream, result: result);
  }

  void cancelSession(String sessionId) {
    if (!_disconnected.isCompleted) {
      _send({
        'method': 'session/cancel',
        'params': {'sessionId': sessionId},
      });
    }
  }

  Future<void> close() async {
    _disconnect(const AcpTransportFailure('ACP 连接已关闭'));
    await Future.wait([_stdout.cancel(), _stderr.cancel(), _closeInput()]);
  }

  Future<void> _closeInput() async {
    try {
      await _input.close();
    } catch (error, stackTrace) {
      developer.log('关闭 ACP 输入失败', error: error, stackTrace: stackTrace);
    }
  }

  Future<AcpJsonObject> _requestObject(
    String method,
    AcpJsonObject params,
  ) async {
    final failure = _failure;
    if (failure != null) throw failure;

    final id = ++_nextId;
    final pending = Completer<Object?>();
    _pending[id] = pending;
    _send({'id': id, 'method': method, 'params': params});
    final result = await pending.future;
    if (result is! AcpJsonObject) {
      throw AcpInvalidResponse('ACP 的 $method 响应缺少结果对象');
    }
    return result;
  }

  void _send(AcpJsonObject frame) {
    final bytes = utf8.encode(AcpJsonRpcCodec.encode(frame));
    try {
      _input.add(bytes);
    } on StateError catch (error) {
      _receiveError(error);
    }
  }

  void _receive(AcpJsonObject frame) {
    if (_disconnected.isCompleted) return;

    final method = frame['method'];
    final id = frame['id'];
    if (method != null) {
      if (frame.containsKey('id')) {
        _send({
          'id': id,
          if (method == 'session/request_permission')
            'result': {
              'outcome': {'outcome': 'cancelled'},
            }
          else
            'error': {'code': -32601, 'message': 'Method not supported'},
        });
      } else if (method == 'session/update') {
        _receiveUpdate(frame['params']);
      }
      return;
    }

    final pending = _pending.remove(id);
    if (pending == null) return;
    if (frame['error'] case {
      'code': final int code,
      'message': final String message,
    }) {
      pending.completeError(AcpRpcError(code, message));
    } else {
      pending.complete(frame['result']);
    }
  }

  void _receiveUpdate(Object? params) {
    if (params case {
      'sessionId': final String sessionId,
      'update': final AcpJsonObject update,
    } when update['sessionUpdate'] == 'agent_message_chunk') {
      final text = switch (update) {
        {'content': {'text': final String text}} => text,
        {'delta': final String text} => text,
        _ => null,
      };
      if (text != null) _prompts[sessionId]?.add(text);
    }
  }

  void _receiveError(Object error) {
    _disconnect(switch (error) {
      FormatException(:final message) => AcpInvalidResponse(
        'ACP 返回了无效的 JSON-RPC 消息：$message',
      ),
      _ => AcpTransportFailure('ACP 通信失败：$error'),
    });
  }

  void _disconnect(Object failure) {
    if (_disconnected.isCompleted) return;
    _failure = failure;
    for (final pending in _pending.values) {
      pending.completeError(failure);
    }
    _pending.clear();
    _disconnected.complete();
  }
}
