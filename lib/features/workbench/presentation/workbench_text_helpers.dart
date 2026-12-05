import 'package:flutter/services.dart';

class WorkbenchTextHelpers {
  const WorkbenchTextHelpers._();

  static const String chineseParagraphIndent = '\u3000\u3000';

  static String formatChineseManuscript(String value) =>
      formatChineseManuscriptWithSelection(value, value.length).text;

  static ({String text, int cursorOffset}) formatChineseManuscriptWithSelection(
    String value,
    int cursorOffset,
  ) {
    final rawCursor = cursorOffset.clamp(0, value.length);
    final normalized = value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final clampedCursor = value
        .substring(0, rawCursor)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .length;
    final lines = normalized.split('\n');
    final outputLines = <String>[];
    var sourceOffset = 0;
    var mappedCursor = -1;
    var emptyRun = 0;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lineStart = sourceOffset;
      final lineEnd = lineStart + line.length;
      final cursorInThisLine =
          mappedCursor == -1 &&
          clampedCursor >= lineStart &&
          clampedCursor <= lineEnd;
      final trimmedLeft = line.replaceFirst(RegExp(r'^[\s\u3000]+'), '');
      final removedLeading = line.length - trimmedLeft.length;
      final trimmed = trimmedLeft.replaceFirst(RegExp(r'[\s\u3000]+$'), '');

      if (trimmed.isEmpty) {
        if (outputLines.isNotEmpty && emptyRun < 2) {
          emptyRun++;
          if (cursorInThisLine) {
            mappedCursor = _joinedLength(outputLines);
          }
          outputLines.add('');
        } else if (cursorInThisLine) {
          mappedCursor = _joinedLength(outputLines);
        }
      } else {
        emptyRun = 0;
        final formattedLine = '$chineseParagraphIndent$trimmed';
        if (cursorInThisLine) {
          final rel = (clampedCursor - lineStart - removedLeading).clamp(
            0,
            trimmed.length,
          );
          final base = _joinedLength(outputLines);
          mappedCursor = base + chineseParagraphIndent.length + rel;
        }
        outputLines.add(formattedLine);
      }
      sourceOffset = lineEnd + 1;
    }

    while (outputLines.isNotEmpty && outputLines.last.isEmpty) {
      outputLines.removeLast();
    }
    final result = outputLines.join('\n');
    return (
      text: result,
      cursorOffset: mappedCursor == -1
          ? result.length
          : mappedCursor.clamp(0, result.length),
    );
  }

  static int _joinedLength(List<String> lines) {
    if (lines.isEmpty) return 0;
    var total = 0;
    for (final line in lines) {
      total += line.length + 1;
    }
    return total;
  }

  static String collapseWhitespace(String value) {
    final buffer = StringBuffer();
    var previousWasWhitespace = false;
    for (final codeUnit in value.codeUnits) {
      if (isWhitespaceCodeUnit(codeUnit)) {
        if (!previousWasWhitespace) {
          buffer.write(' ');
        }
        previousWasWhitespace = true;
      } else {
        buffer.writeCharCode(codeUnit);
        previousWasWhitespace = false;
      }
    }
    return buffer.toString();
  }

  static String removeWhitespace(String value) {
    final buffer = StringBuffer();
    for (final codeUnit in value.codeUnits) {
      if (!isWhitespaceCodeUnit(codeUnit)) {
        buffer.writeCharCode(codeUnit);
      }
    }
    return buffer.toString();
  }

  static bool isWhitespaceCodeUnit(int codeUnit) {
    return codeUnit == 0x20 ||
        codeUnit == 0x09 ||
        codeUnit == 0x0A ||
        codeUnit == 0x0D ||
        codeUnit == 0x0B ||
        codeUnit == 0x0C;
  }
}

class ChineseParagraphIndentFormatter extends TextInputFormatter {
  const ChineseParagraphIndentFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      return newValue;
    }
    if (!newValue.selection.isCollapsed) {
      return newValue;
    }
    final cursor = newValue.selection.baseOffset;
    if (cursor <= 0 || cursor > newValue.text.length) return newValue;
    if (newValue.text.codeUnitAt(cursor - 1) != 0x0A) return newValue;
    final replacedLength =
        oldValue.selection.isValid && !oldValue.selection.isCollapsed
        ? oldValue.selection.end - oldValue.selection.start
        : 0;
    final expectedLength = oldValue.text.length - replacedLength + 1;
    if (newValue.text.length != expectedLength) return newValue;

    final prevLineStart = cursor >= 2
        ? newValue.text.lastIndexOf('\n', cursor - 2) + 1
        : 0;
    final prevLine = newValue.text.substring(prevLineStart, cursor - 1);
    if (prevLine.trim().isEmpty) {
      if (prevLine.isNotEmpty) {
        final cleaned =
            '${newValue.text.substring(0, prevLineStart)}\n${newValue.text.substring(cursor)}';
        return TextEditingValue(
          text: cleaned,
          selection: TextSelection.collapsed(offset: prevLineStart + 1),
        );
      }
      return newValue;
    }
    final inserted =
        '${newValue.text.substring(0, cursor)}${WorkbenchTextHelpers.chineseParagraphIndent}${newValue.text.substring(cursor)}';
    return TextEditingValue(
      text: inserted,
      selection: TextSelection.collapsed(
        offset: cursor + WorkbenchTextHelpers.chineseParagraphIndent.length,
      ),
    );
  }
}
