import 'package:flutter/services.dart';

class WorkbenchTextHelpers {
  const WorkbenchTextHelpers._();

  static const String chineseParagraphIndent = '\u3000\u3000';

  static String formatChineseManuscript(String value) {
    final normalized = value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final paragraphs = <String>[];
    for (final line in lines) {
      final trimmed = line
          .replaceFirst(RegExp(r'^[\s\u3000]+'), '')
          .replaceFirst(RegExp(r'[\s\u3000]+$'), '');
      if (trimmed.isEmpty) continue;
      paragraphs.add('$chineseParagraphIndent$trimmed');
    }
    return paragraphs.join('\n\n');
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
    final delta = newValue.text.length - oldValue.text.length;
    if (delta != 1) return newValue;
    final cursor = newValue.selection.baseOffset;
    if (cursor <= 0 || cursor > newValue.text.length) return newValue;
    if (newValue.text.codeUnitAt(cursor - 1) != 0x0A) return newValue;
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
