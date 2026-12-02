import 'dart:convert';

typedef AcpJsonObject = Map<String, Object?>;

abstract final class AcpJsonRpcCodec {
  static String encode(AcpJsonObject frame) =>
      '${jsonEncode({...frame, 'jsonrpc': '2.0'})}\n';

  static AcpJsonObject decode(String line) {
    final frame = jsonDecode(line);
    if (frame is! AcpJsonObject || frame['jsonrpc'] != '2.0') {
      throw const FormatException('Expected a JSON-RPC 2.0 object');
    }

    final id = frame['id'];
    if (id != null && id is! String && id is! num) {
      throw const FormatException('Invalid JSON-RPC id');
    }

    final hasResult = frame.containsKey('result');
    final hasError = frame.containsKey('error');
    if (frame.containsKey('method')) {
      final params = frame['params'];
      if (frame['method'] is! String ||
          hasResult ||
          hasError ||
          (frame.containsKey('params') &&
              params is! AcpJsonObject &&
              params is! List<Object?>)) {
        throw const FormatException('Invalid JSON-RPC call');
      }
    } else if (!frame.containsKey('id') || hasResult == hasError) {
      throw const FormatException('Invalid JSON-RPC response');
    }
    if (hasError) {
      if (frame['error'] case {'code': int _, 'message': String _}) {
        return frame;
      }
      throw const FormatException('Invalid JSON-RPC error');
    }
    return frame;
  }
}
