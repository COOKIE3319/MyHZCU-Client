import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'dorm_lock_models.dart';

/// GATT service & characteristic UUIDs for the two supported lock PCB families.
class BleLockUuidSet {
  const BleLockUuidSet({
    required this.family,
    required this.service,
    required this.write,
    required this.read,
  });

  final String family;
  final String service;
  final String write;
  final String read;

  static const ti = BleLockUuidSet(
    family: 'TI',
    service: 'f000c0e0-0451-4000-b000-000000000000',
    write: 'f000c0e1-0451-4000-b000-000000000000',
    read: 'f000c0e2-0451-4000-b000-000000000000',
  );

  static const zg = BleLockUuidSet(
    family: 'ZG',
    service: '0000fff0-0000-1000-8000-00805f9b34fb',
    write: '0000fff2-0000-1000-8000-00805f9b34fb',
    read: '0000fff1-0000-1000-8000-00805f9b34fb',
  );
}

/// Pure-Dart framing, MD5 authentication, and bit-reversed CRC-16 protocol for
/// HZCU dormitory BLE smart locks (matching `HZCU-AndroidBLEKey`).
final class DormLockProtocol {
  DormLockProtocol._();

  static const int cmdGetToken = 0x0001;
  static const int cmdGetTokenResp = 0xF001;
  static const int cmdLockAction = 0x000D;
  static const int cmdLockActionResp = 0xF00D;

  static const int actionOpen = 1;
  static const int actionClose = 2;

  /// Normalizes known BLE advertising prefixes (`BLDLOCK` / `CLELOCK` -> `BLELOCK`).
  static String normalizeDeviceName(String name) => name
      .trim()
      .toUpperCase()
      .replaceAll('BLDLOCK', 'BLELOCK')
      .replaceAll('CLELOCK', 'BLELOCK');

  /// Picks primary and fallback GATT UUID sets based on advertised device name.
  static List<BleLockUuidSet> uuidCandidatesForName(String rawName) {
    final norm = normalizeDeviceName(rawName);
    final isZg = norm.contains('TMC_') || norm.contains('TP_');
    return isZg
        ? const [BleLockUuidSet.zg, BleLockUuidSet.ti]
        : const [BleLockUuidSet.ti, BleLockUuidSet.zg];
  }

  /// Firmware build date after `200629` uses the 140-byte extended lock payload.
  static bool isNewFirmware(String hardVersion) {
    final parts = hardVersion.split('.');
    return parts.length >= 5 && parts.last.compareTo('200629') > 0;
  }

  /// Builds a framed packet:
  /// `[0xAA, 0x11, 0x77, 0xDD] + len(2B BE) + cmdId(2B BE) + seq(2B BE) + payload + crc16(2B BE)`.
  static Uint8List pack(int cmdId, int seq, [Uint8List? payload]) {
    final body = payload ?? Uint8List(0);
    final buf = Uint8List(10 + body.length + 2);
    final bd = ByteData.sublistView(buf);
    buf[0] = 0xAA;
    buf[1] = 0x11;
    buf[2] = 0x77;
    buf[3] = 0xDD;
    bd.setUint16(4, body.length + 4, Endian.big);
    bd.setUint16(6, cmdId & 0xFFFF, Endian.big);
    bd.setUint16(8, seq & 0xFFFF, Endian.big);
    if (body.isNotEmpty) {
      buf.setRange(10, 10 + body.length, body);
    }
    final checksum = crc16(Uint8List.sublistView(buf, 0, 10 + body.length));
    bd.setUint16(10 + body.length, checksum, Endian.big);
    return buf;
  }

  static Uint8List buildGetTokenReq(int seq) => pack(cmdGetToken, seq);

  static Uint8List buildLockActionReq({
    required Uint8List token,
    required DormLockKey key,
    required int seq,
    int action = actionOpen,
    DateTime? now,
  }) {
    final newFw = isNewFirmware(key.hardVersion);
    final payload = Uint8List(newFw ? 140 : 83);
    final pv = ByteData.sublistView(payload);

    void writeAscii(int offset, String value, int maxLen) {
      final bytes = utf8.encode(value);
      final count = math.min(bytes.length, maxLen);
      payload.setRange(offset, offset + count, bytes);
    }

    pv.setUint16(0, action, Endian.big);
    writeAscii(2, key.loginName, 18);
    writeAscii(20, key.expireTime, 10);
    writeAscii(30, key.createTime, 10);
    pv.setUint16(40, key.adminFlag, Endian.big);

    final keyBytes = hexToBytes(key.keyId);
    final md5Input = Uint8List(keyBytes.length + token.length);
    md5Input.setRange(0, keyBytes.length, keyBytes);
    md5Input.setRange(keyBytes.length, md5Input.length, token);
    payload.setRange(42, 58, md5(md5Input));

    final t = now ?? DateTime.now();
    final ts =
        '${t.year.toString().padLeft(4, '0')}'
        '${t.month.toString().padLeft(2, '0')}'
        '${t.day.toString().padLeft(2, '0')}'
        '${t.hour.toString().padLeft(2, '0')}'
        '${t.minute.toString().padLeft(2, '0')}'
        '${t.second.toString().padLeft(2, '0')}'
        '${t.millisecond.toString().padLeft(3, '0')}';
    writeAscii(58, ts, 17);

    pv.setUint16(75, key.isReverse, Endian.big);
    pv.setUint16(77, key.delayRestore, Endian.big);
    pv.setUint16(79, key.motorOpen, Endian.big);
    pv.setUint16(81, key.motorClose, Endian.big);

    if (newFw) {
      writeAscii(83, key.serverAddress, 37);
      pv.setUint16(136, 0, Endian.big);
      pv.setUint16(138, key.openReverseType, Endian.big);
    }

    return pack(cmdLockAction, seq, payload);
  }

  /// Extracts complete protocol frames from a rolling BLE notification buffer.
  static ({List<Uint8List> frames, Uint8List rest}) extractFrames(
    Uint8List buf,
  ) {
    final frames = <Uint8List>[];
    var i = 0;
    while (i + 8 <= buf.length) {
      if (buf[i] != 0xAA ||
          buf[i + 1] != 0x11 ||
          buf[i + 2] != 0x77 ||
          buf[i + 3] != 0xDD) {
        i++;
        continue;
      }
      if (i + 6 > buf.length) {
        break;
      }
      final bd = ByteData.sublistView(buf, i);
      final dataLen = bd.getUint16(4, Endian.big);
      final total = 6 + dataLen + 2;
      if (total < 12 || dataLen > 512) {
        i++;
        continue;
      }
      if (i + total > buf.length) {
        break;
      }
      frames.add(Uint8List.fromList(Uint8List.sublistView(buf, i, i + total)));
      i += total;
    }
    return (
      frames: frames,
      rest: Uint8List.fromList(Uint8List.sublistView(buf, i)),
    );
  }

  static bool verifyFrame(Uint8List frame) {
    if (frame.length < 12) {
      return false;
    }
    if (frame[0] != 0xAA ||
        frame[1] != 0x11 ||
        frame[2] != 0x77 ||
        frame[3] != 0xDD) {
      return false;
    }
    final bd = ByteData.sublistView(frame);
    final dataLen = bd.getUint16(4, Endian.big);
    final total = 6 + dataLen + 2;
    if (total != frame.length) {
      return false;
    }
    return bd.getUint16(total - 2, Endian.big) ==
        crc16(Uint8List.sublistView(frame, 0, total - 2));
  }

  static int frameCommandId(Uint8List frame) =>
      ByteData.sublistView(frame).getUint16(6, Endian.big);

  static int frameStatusCode(Uint8List frame) =>
      ByteData.sublistView(frame).getUint16(10, Endian.big);

  /// Bit-reversed CRC-16 (poly `0x1021`, init `0x0000`, reflect input & output).
  static int crc16(Uint8List bytes) {
    var crc = 0;
    for (final b in bytes) {
      crc ^= _reverseBits8(b) << 8;
      for (var i = 0; i < 8; i++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    return _reverseBits16(crc);
  }

  static int _reverseBits8(int v) {
    var out = 0;
    for (var i = 0; i < 8; i++) {
      if ((v & (1 << i)) != 0) {
        out |= 1 << (7 - i);
      }
    }
    return out & 0xFF;
  }

  static int _reverseBits16(int v) {
    var out = 0;
    for (var i = 0; i < 16; i++) {
      if ((v & (1 << i)) != 0) {
        out |= 1 << (15 - i);
      }
    }
    return out & 0xFFFF;
  }

  /// Pure-Dart MD5 returning 16 raw bytes (32-bit unsigned safe on VM & Web).
  static final List<int> _md5T = [
    for (var i = 0; i < 64; i++)
      (math.sin(i + 1).abs() * 4294967296.0).floor() & 0xFFFFFFFF,
  ];

  static const List<int> _md5S = [
    7,
    12,
    17,
    22,
    7,
    12,
    17,
    22,
    7,
    12,
    17,
    22,
    7,
    12,
    17,
    22,
    5,
    9,
    14,
    20,
    5,
    9,
    14,
    20,
    5,
    9,
    14,
    20,
    5,
    9,
    14,
    20,
    4,
    11,
    16,
    23,
    4,
    11,
    16,
    23,
    4,
    11,
    16,
    23,
    4,
    11,
    16,
    23,
    6,
    10,
    15,
    21,
    6,
    10,
    15,
    21,
    6,
    10,
    15,
    21,
    6,
    10,
    15,
    21,
  ];

  static Uint8List md5(Uint8List input) {
    final len = input.length;
    var padLen = 56 - (len % 64);
    if (padLen <= 0) {
      padLen += 64;
    }
    final padded = Uint8List(len + padLen + 8);
    padded.setRange(0, len, input);
    padded[len] = 0x80;
    final bitLen = len * 8;
    final pd = ByteData.sublistView(padded);
    pd.setUint32(len + padLen, bitLen & 0xFFFFFFFF, Endian.little);
    pd.setUint32(
      len + padLen + 4,
      (bitLen ~/ 4294967296) & 0xFFFFFFFF,
      Endian.little,
    );

    var a0 = 0x67452301;
    var b0 = 0xEFCDAB89;
    var c0 = 0x98BADCFE;
    var d0 = 0x10325476;

    final m = Uint32List(16);
    for (var offset = 0; offset < padded.length; offset += 64) {
      for (var j = 0; j < 16; j++) {
        m[j] = pd.getUint32(offset + j * 4, Endian.little);
      }
      var a = a0;
      var b = b0;
      var c = c0;
      var d = d0;
      for (var j = 0; j < 64; j++) {
        int f;
        int g;
        if (j < 16) {
          f = (b & c) | ((~b & 0xFFFFFFFF) & d);
          g = j;
        } else if (j < 32) {
          f = (d & b) | ((~d & 0xFFFFFFFF) & c);
          g = (5 * j + 1) % 16;
        } else if (j < 48) {
          f = b ^ c ^ d;
          g = (3 * j + 5) % 16;
        } else {
          f = c ^ (b | (~d & 0xFFFFFFFF));
          g = (7 * j) % 16;
        }
        f = (f + a + _md5T[j] + m[g]) & 0xFFFFFFFF;
        a = d;
        d = c;
        c = b;
        final shift = _md5S[j];
        final rot = ((f << shift) | (f >>> (32 - shift))) & 0xFFFFFFFF;
        b = (b + rot) & 0xFFFFFFFF;
      }
      a0 = (a0 + a) & 0xFFFFFFFF;
      b0 = (b0 + b) & 0xFFFFFFFF;
      c0 = (c0 + c) & 0xFFFFFFFF;
      d0 = (d0 + d) & 0xFFFFFFFF;
    }

    final out = Uint8List(16);
    final od = ByteData.sublistView(out);
    od.setUint32(0, a0, Endian.little);
    od.setUint32(4, b0, Endian.little);
    od.setUint32(8, c0, Endian.little);
    od.setUint32(12, d0, Endian.little);
    return out;
  }

  static Uint8List hexToBytes(String hex) {
    final clean = hex.trim();
    final out = Uint8List(clean.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static String bytesToHex(Uint8List bytes) {
    final buf = StringBuffer();
    for (final b in bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }
}
