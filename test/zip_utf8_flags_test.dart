import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/features/import_export/data/zip_utf8_flags.dart';

void main() {
  test(
    'ensureZipUtf8FilenameFlags marks Chinese ZIP filenames with UTF-8 flag',
    () async {
      if (Platform.isWindows) return;
      final dir = await Directory.systemTemp.createTemp('zip-utf8-test-');
      addTearDown(() => dir.delete(recursive: true));

      final contentDir = Directory('${dir.path}/测试作品')..createSync();
      File('${contentDir.path}/第一章_潮声.md').writeAsStringSync('潮水退去。');
      final zipFile = File('${dir.path}/测试作品-导出.zip');
      final zipResult = Process.runSync('/usr/bin/zip', [
        '-qr',
        zipFile.path,
        '测试作品',
      ], workingDirectory: dir.path);
      expect(zipResult.exitCode, 0);

      ensureZipUtf8FilenameFlags(zipFile);

      const script =
          'import sys, zipfile; '
          'zf = zipfile.ZipFile(sys.argv[1]); '
          'print("\\n".join(i.filename for i in zf.infolist())); '
          'assert all((i.flag_bits & 0x800) != 0 for i in zf.infolist())';
      final pyResult = Process.runSync('python3', ['-c', script, zipFile.path]);
      expect(pyResult.exitCode, 0, reason: '${pyResult.stderr}');
      expect(pyResult.stdout.toString(), contains('测试作品/第一章_潮声.md'));
    },
  );
}
