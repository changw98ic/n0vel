import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/logging/app_event_log_storage.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/features/workbench/data/workbench_ai_controller.dart';

const _done = 'data: [DONE]\n\n';

void main() {
  test(
    'NET-00 split UTF-8 and SSE boundaries preserve the complete reply',
    () async {
      final server = await _serve((request, _) async {
        final response = _sse(request);
        final bytes = utf8.encode(_openAiDelta('月光'));
        final split = bytes.indexOf(utf8.encode('月').first) + 1;
        response.add(bytes.sublist(0, split));
        await response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 15));
        response.add(bytes.sublist(split));
        response.write(_openAiDelta('落下。'));
        response.write(_done);
        await response.close();
      });
      final client = createDefaultAppLlmClient();
      final replies = await Future.wait(
        List.generate(12, (_) async {
          final chunks = <String>[];
          final result = await client.chat(
            _request(server, onPartialText: chunks.add),
          );
          return [result.text, chunks];
        }),
      );

      expect(
        replies,
        everyElement([
          '月光落下。',
          ['月光', '落下。'],
        ]),
      );
    },
  );

  test(
    'NET-01 incomplete reply fails and the next editorial request reaches the recovered provider',
    () async {
      var recovered = false;
      var recoveredRequests = 0;
      final server = await _serve((request, body) async {
        if (recovered) {
          recoveredRequests++;
          if (body['stream'] == true) {
            await (_sse(request)
                  ..write(_openAiDelta('完整答复。'))
                  ..write(_done))
                .close();
          } else {
            await (request.response
                  ..headers.contentType = ContentType.json
                  ..write(
                    jsonEncode({
                      'choices': [
                        {
                          'message': {'content': '完整答复。'},
                        },
                      ],
                    }),
                  ))
                .close();
          }
        } else if (body['stream'] == true) {
          await (_sse(request)..write(_openAiDelta('答复只写了一半'))).close();
        } else {
          await (request.response..statusCode = HttpStatus.serviceUnavailable)
              .close();
        }
      });
      final logStorage = _RecordedEvents();
      final eventLog = AppEventLog(storage: logStorage);
      final settings = AppSettingsStore(
        storage: InMemoryAppSettingsStorage(),
        llmClient: createDefaultAppLlmClient(),
        eventLog: eventLog,
      );
      addTearDown(settings.dispose);
      final workspace = AppWorkspaceStore(
        storage: InMemoryAppWorkspaceStorage(),
      );
      addTearDown(workspace.dispose);
      await settings.setAiConnectionMode(AiConnectionMode.byok);
      final saved = await settings.save(
        providerName: 'OpenAI 兼容服务',
        baseUrl: _baseUrl(server),
        model: 'local-fixture-model',
        apiKey: '',
        timeout: const AppLlmTimeoutConfig.uniform(5000),
      );
      expect(saved.succeededWithoutWarnings, isTrue);
      final controller = WorkbenchAiController(
        settingsStore: settings,
        workspaceStore: workspace,
        eventLog: eventLog,
      );

      final first = await _editorialReply(controller).then<Object>(
        (text) => text,
        onError: (Object error, StackTrace stack) {
          if (error is AiRequestException) return error;
          Error.throwWithStackTrace(error, stack);
        },
      );
      recovered = true;
      final second = await _editorialReply(controller);
      final statuses = [
        for (final entry in logStorage.entries)
          if (entry.action == 'llm.chat') entry.status,
      ];

      expect(
        {
          'firstFailed': first is AiRequestException,
          'secondReply': second,
          'requestsAfterRecovery': recoveredRequests,
          'eventStatuses': statuses,
        },
        {
          'firstFailed': true,
          'secondReply': '完整答复。',
          'requestsAfterRecovery': 1,
          'eventStatuses': [
            AppEventLogStatus.failed,
            AppEventLogStatus.succeeded,
          ],
        },
        reason: 'first editorial outcome: $first',
      );
    },
  );

  test('NET-02 an Anthropic error event after text fails the reply', () async {
    final server = await _serve((request, body) async {
      if (body['stream'] != true) {
        await (request.response..statusCode = HttpStatus.serviceUnavailable)
            .close();
        return;
      }
      final response = _sse(request);
      response.write(
        'event: message_start\n'
        'data: {"type":"message_start","message":{"id":"fixture-1",'
        '"type":"message","role":"assistant","model":"local-fixture-model",'
        '"content":[],"stop_reason":null,"stop_sequence":null,'
        '"usage":{"input_tokens":2,"output_tokens":0}}}\n\n',
      );
      response.write(
        'event: content_block_start\n'
        'data: {"type":"content_block_start","index":0,'
        '"content_block":{"type":"text","text":""}}\n\n',
      );
      response.write('event: content_block_delta\n');
      response.write(
        'data: {"type":"content_block_delta","index":0,'
        '"delta":{"type":"text_delta","text":"只收到第一段"}}\n\n',
      );
      await response.flush();
      response.write('event: error\n');
      response.write(
        'data: {"type":"error","error":{"type":"overloaded_error",'
        '"message":"The provider could not finish the reply"}}\n\n',
      );
      await response.close();
    });
    final result = await createDefaultAppLlmClient().chat(
      _request(server, provider: AppLlmProvider.anthropic),
    );

    expect(
      result.succeeded,
      isFalse,
      reason: 'the provider sent an error after the text ${result.text}',
    );
  });

  test('NET-03 damaged UTF-8 is surfaced before publishing text', () async {
    final server = await _serve((request, body) async {
      if (body['stream'] != true) {
        await (request.response..statusCode = HttpStatus.serviceUnavailable)
            .close();
        return;
      }
      final delta = utf8.encode(_openAiDelta('月光。')).toList();
      delta.removeAt(delta.indexOf(utf8.encode('月').first) + 1);
      await (_sse(request)
            ..add(delta)
            ..write(_done))
          .close();
    });
    final result = await createDefaultAppLlmClient().chat(_request(server));

    expect(
      result.succeeded,
      isFalse,
      reason: 'damaged reply published as ${result.text}',
    );
  });

  test(
    'NET-04 transport abort after the first delta is reported as failure',
    () async {
      final server = await _serve(
        (request, _) => (_sse(request)..write(_openAiDelta('已收到的片段'))).flush(),
      );
      final arrived = Completer<String>();
      final pending = createDefaultAppLlmClient().chat(
        _request(server, onPartialText: arrived.complete),
      );
      expect(
        await arrived.future.timeout(const Duration(seconds: 4)),
        '已收到的片段',
      );
      await server.close(force: true);
      final result = await pending;

      expect(result.succeeded, isFalse);
      expect(
        result.failureKind,
        anyOf(AppLlmFailureKind.network, AppLlmFailureKind.server),
      );
    },
  );

  test(
    'NET-05 an idle open response produces a timeout after the first delta',
    () async {
      final server = await _serve(
        (request, _) => (_sse(request)..write(_openAiDelta('暂时只有这一段'))).flush(),
      );
      final chunks = <String>[];
      final result = await createDefaultAppLlmClient().chat(
        _request(
          server,
          onPartialText: chunks.add,
          timeout: const AppLlmTimeoutConfig(
            connectTimeoutMs: 5000,
            sendTimeoutMs: 5000,
            receiveTimeoutMs: 5000,
            idleTimeoutMs: 500,
          ),
        ),
      );

      expect(chunks, ['暂时只有这一段']);
      expect(result.succeeded, isFalse);
      expect(result.failureKind, AppLlmFailureKind.timeout);
    },
  );

  test(
    'NET-06 a temporary HTTP error recovers through the retrying gateway',
    () async {
      var requests = 0;
      final server = await _serve((request, _) async {
        requests++;
        if (requests == 1) {
          await (request.response..statusCode = HttpStatus.serviceUnavailable)
              .close();
          return;
        }
        await (_sse(request)
              ..write(_openAiDelta('恢复后的答复。'))
              ..write(_done))
            .close();
      });
      final gateway = AppLlmClientGateway(
        delegate: createDefaultAppLlmClient(),
        maxRetries: 2,
        baseDelayMs: 1,
      );
      addTearDown(gateway.shutdownPhysicalDispatches);
      final result = await gateway.chat(_request(server));

      expect(result.text, '恢复后的答复。');
      expect(requests, 2);
    },
  );
}

Future<String> _editorialReply(WorkbenchAiController controller) =>
    controller.requestEditorialChatReply(
      history: const [EditorialChatMessage(isUser: true, text: '给这段正文一个建议。')],
      metadata: const AiRequestMetadata(
        providerSummary: '本地测试服务',
        endpointLabel: '127.0.0.1',
        styleSummary: '',
        sceneSummary: '',
        characterSummary: '',
        worldSummary: '',
      ),
      draftText: '清风吹过窗沿。',
      openMarkCount: 0,
    );

Future<HttpServer> _serve(
  Future<void> Function(HttpRequest request, Map<String, Object?> body) handle,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final subscription = server.listen((request) async {
    final body =
        jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, Object?>;
    await handle(request, body);
  });
  addTearDown(() async {
    await server.close(force: true);
    await subscription.cancel();
  });
  return server;
}

HttpResponse _sse(HttpRequest request) => request.response
  ..bufferOutput = false
  ..headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');

String _baseUrl(HttpServer server) => 'http://127.0.0.1:${server.port}';

String _openAiDelta(String text) =>
    'data: ${jsonEncode({
      'choices': [
        {
          'delta': {'content': text},
          'index': 0,
        },
      ],
    })}\n\n';

AppLlmChatRequest _request(
  HttpServer server, {
  AppLlmProvider provider = AppLlmProvider.openaiCompatible,
  void Function(String)? onPartialText,
  AppLlmTimeoutConfig timeout = const AppLlmTimeoutConfig.uniform(5000),
}) => AppLlmChatRequest(
  baseUrl: _baseUrl(server),
  apiKey: '',
  model: 'local-fixture-model',
  timeout: timeout,
  messages: const [AppLlmChatMessage(role: 'user', content: '写一句简短答复。')],
  provider: provider,
  onPartialText: onPartialText,
);

class _RecordedEvents implements AppEventLogStorage {
  final entries = <AppEventLogEntry>[];

  @override
  Future<void> write(AppEventLogEntry entry) async => entries.add(entry);
}
