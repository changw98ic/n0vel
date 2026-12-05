import 'dart:io';
import 'dart:typed_data';

/// Sets ZIP General Purpose Bit Flag bit 11 (0x0800, UTF-8 filename encoding)
/// on every Central Directory header and its matching Local File header.
///
/// macOS `/usr/bin/zip` (Info-ZIP 3.0) writes UTF-8 filename bytes without
/// setting bit 11, causing third-party tools such as Python `zipfile` to decode
/// non-ASCII filenames as CP437. Updating the flag bit in place preserves all
/// archive offsets, sizes, and CRCs.
void ensureZipUtf8FilenameFlags(File zipFile) {
  if (!zipFile.existsSync()) return;
  final bytes = zipFile.readAsBytesSync();
  if (bytes.length < 22) return;

  final data = ByteData.sublistView(bytes);
  final minEocdOffset = bytes.length > 65557 ? bytes.length - 65557 : 0;
  var eocdOffset = -1;
  for (var i = bytes.length - 22; i >= minEocdOffset; i--) {
    if (data.getUint32(i, Endian.little) == 0x06054b50) {
      final commentLength = data.getUint16(i + 20, Endian.little);
      if (i + 22 + commentLength == bytes.length) {
        eocdOffset = i;
        break;
      }
    }
  }
  if (eocdOffset < 0) return;

  final totalEntries = data.getUint16(eocdOffset + 10, Endian.little);
  var cdOffset = data.getUint32(eocdOffset + 16, Endian.little);
  var modified = false;

  for (var entry = 0; entry < totalEntries; entry++) {
    if (cdOffset + 46 > bytes.length) break;
    if (data.getUint32(cdOffset, Endian.little) != 0x02014b50) break;

    if ((bytes[cdOffset + 9] & 0x08) == 0) {
      bytes[cdOffset + 9] |= 0x08;
      modified = true;
    }

    final localHeaderOffset = data.getUint32(cdOffset + 42, Endian.little);
    if (localHeaderOffset + 30 <= bytes.length &&
        data.getUint32(localHeaderOffset, Endian.little) == 0x04034b50 &&
        (bytes[localHeaderOffset + 7] & 0x08) == 0) {
      bytes[localHeaderOffset + 7] |= 0x08;
      modified = true;
    }

    final nameLen = data.getUint16(cdOffset + 28, Endian.little);
    final extraLen = data.getUint16(cdOffset + 30, Endian.little);
    final commentLen = data.getUint16(cdOffset + 32, Endian.little);
    cdOffset += 46 + nameLen + extraLen + commentLen;
  }

  if (modified) {
    zipFile.writeAsBytesSync(bytes, flush: true);
  }
}
