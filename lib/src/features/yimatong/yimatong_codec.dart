import 'dart:convert';
import 'dart:typed_data';

/// Decoded virtual campus card payload from an 一码通 QR code.
///
/// Format: `<UPPER_HEX_3DES_ECB_NOPADDING>,<CRC16_CCITT_FALSE_OF_HEX_ASCII>`
/// Plaintext (GB2312 CSV with trailing comma):
/// `version,type,agentId,clientId,accNum,cardSid,accName,percode,authNum,cardAccNum,unixtime,flag,`
class YimatongCardSnapshot {
  const YimatongCardSnapshot({
    required this.version,
    required this.type,
    required this.agentId,
    required this.clientId,
    required this.accNum,
    required this.cardSid,
    required this.accName,
    required this.accNameGb2312Base64,
    required this.percode,
    required this.authNum,
    required this.cardAccNum,
    required this.unixTime,
    required this.flag,
    required this.rawQrCode,
    required this.crcGiven,
    required this.crcCalc,
    required this.derivedKeyHex,
    this.isOffline = false,
  });

  final int version;
  final int type;
  final int agentId;
  final int clientId;
  final String accNum;
  final String cardSid;
  final String accName;

  /// Exact raw GB2312 bytes of [accName] captured from a live server QR code,
  /// enabling lossless offline re-encryption without a large GBK code table.
  final String accNameGb2312Base64;
  final String percode;
  final String authNum;
  final String cardAccNum;
  final int unixTime;
  final int flag;
  final String rawQrCode;
  final int crcGiven;
  final int crcCalc;
  final String derivedKeyHex;
  final bool isOffline;

  bool get crcMatch => crcGiven == crcCalc;

  int get clientCode => (clientId << 8) | (agentId & 0xFF);

  DateTime get issuedAt => DateTime.fromMillisecondsSinceEpoch(unixTime * 1000);

  /// Standard 20-char uppercase hex representation of [cardSid].
  String get cardSidStd {
    final parsed = int.tryParse(cardSid);
    if (parsed == null) {
      return '';
    }
    final hex = (parsed & 0xFFFFFFFF)
        .toRadixString(16)
        .toUpperCase()
        .padLeft(8, '0');
    return hex.padRight(20, '0');
  }

  bool get canGenerateOffline =>
      accNum.isNotEmpty &&
      cardSid.isNotEmpty &&
      cardAccNum.isNotEmpty &&
      percode.isNotEmpty;

  YimatongCardSnapshot copyWith({
    String? accName,
    String? authNum,
    int? unixTime,
    String? rawQrCode,
    int? crcGiven,
    int? crcCalc,
    bool? isOffline,
  }) {
    return YimatongCardSnapshot(
      version: version,
      type: type,
      agentId: agentId,
      clientId: clientId,
      accNum: accNum,
      cardSid: cardSid,
      accName: accName ?? this.accName,
      accNameGb2312Base64: accNameGb2312Base64,
      percode: percode,
      authNum: authNum ?? this.authNum,
      cardAccNum: cardAccNum,
      unixTime: unixTime ?? this.unixTime,
      flag: flag,
      rawQrCode: rawQrCode ?? this.rawQrCode,
      crcGiven: crcGiven ?? this.crcGiven,
      crcCalc: crcCalc ?? this.crcCalc,
      derivedKeyHex: derivedKeyHex,
      isOffline: isOffline ?? this.isOffline,
    );
  }

  Map<String, Object?> toJson() => {
    'version': version,
    'type': type,
    'agentId': agentId,
    'clientId': clientId,
    'accNum': accNum,
    'cardSid': cardSid,
    'accName': accName,
    'accNameGb2312Base64': accNameGb2312Base64,
    'percode': percode,
    'authNum': authNum,
    'cardAccNum': cardAccNum,
    'unixTime': unixTime,
    'flag': flag,
    'rawQrCode': rawQrCode,
    'crcGiven': crcGiven,
    'crcCalc': crcCalc,
    'derivedKeyHex': derivedKeyHex,
    'isOffline': isOffline,
  };

  String encode() => jsonEncode(toJson());

  static YimatongCardSnapshot? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final version = decoded['version'];
      final type = decoded['type'];
      final agentId = decoded['agentId'];
      final clientId = decoded['clientId'];
      final accNum = decoded['accNum'];
      final cardSid = decoded['cardSid'];
      final accName = decoded['accName'];
      final accNameGb2312Base64 = decoded['accNameGb2312Base64'];
      final percode = decoded['percode'];
      final authNum = decoded['authNum'];
      final cardAccNum = decoded['cardAccNum'];
      final unixTime = decoded['unixTime'];
      final flag = decoded['flag'];
      final rawQrCode = decoded['rawQrCode'];
      final crcGiven = decoded['crcGiven'];
      final crcCalc = decoded['crcCalc'];
      final derivedKeyHex = decoded['derivedKeyHex'];
      if (version is! int ||
          type is! int ||
          agentId is! int ||
          clientId is! int ||
          accNum is! String ||
          cardSid is! String ||
          accName is! String ||
          accNameGb2312Base64 is! String ||
          percode is! String ||
          authNum is! String ||
          cardAccNum is! String ||
          unixTime is! int ||
          flag is! int ||
          rawQrCode is! String ||
          crcGiven is! int ||
          crcCalc is! int ||
          derivedKeyHex is! String) {
        return null;
      }
      return YimatongCardSnapshot(
        version: version,
        type: type,
        agentId: agentId,
        clientId: clientId,
        accNum: accNum,
        cardSid: cardSid,
        accName: accName,
        accNameGb2312Base64: accNameGb2312Base64,
        percode: percode,
        authNum: authNum,
        cardAccNum: cardAccNum,
        unixTime: unixTime,
        flag: flag,
        rawQrCode: rawQrCode,
        crcGiven: crcGiven,
        crcCalc: crcCalc,
        derivedKeyHex: derivedKeyHex,
        isOffline: decoded['isOffline'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Pure-Dart 3DES-ECB + CRC-16/CCITT-FALSE codec for HZCU 一码通 virtual cards.
class YimatongCardCodec {
  const YimatongCardCodec._();

  /// Known HZCU deployment client code (`0x0A00D5` -> clientId=2560, agentId=213).
  static const int defaultClientCode = 655573;

  static ({int clientId, int agentId}) splitClientCode(int clientCode) {
    final hex = (clientCode & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return (
      clientId: int.parse(hex.substring(0, 4), radix: 16),
      agentId: int.parse(hex.substring(4, 6), radix: 16),
    );
  }

  /// Derives the 24-byte 3DES key (`K1 || K2 || K1`) from [clientId] and [agentId].
  static Uint8List deriveKey(int clientId, int agentId) {
    final key = Uint8List(16);
    key[0] = agentId & 0xFF;
    key[1] = clientId & 0xFF;
    key[2] = (clientId >> 8) & 0xFF;
    key[3] = 0;
    for (var i = 4; i < 8; i++) {
      key[i] = (~key[i - 4]) & 0xFF;
    }
    for (var i = 8; i < 12; i++) {
      key[i] = (key[i - 8] ^ key[16 - i - 1]) & 0xFF;
    }
    key[12] = (key[8] ^ 0xA1) & 0xFF;
    key[13] = (key[9] ^ 0x1B) & 0xFF;
    key[14] = (key[10] ^ 0xC1) & 0xFF;
    key[15] = (key[11] ^ 0x1D) & 0xFF;
    final expanded = Uint8List(24);
    expanded.setRange(0, 16, key);
    expanded.setRange(16, 24, key.sublist(0, 8));
    return expanded;
  }

  /// CRC-16/CCITT-FALSE (poly `0x1021`, init `0x0000`, no reflect, no xorout).
  static int crc16(Uint8List bytes) {
    var crc = 0;
    for (final byte in bytes) {
      crc ^= (byte & 0xFF) << 8;
      for (var bit = 0; bit < 8; bit++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    return crc & 0xFFFF;
  }

  /// Decodes a `<HEX>,<CRC>` virtual card QR string.
  ///
  /// Pass [knownName] (from `geteasyuserinfo`) so Chinese names display cleanly
  /// without bundling a GB2312 lookup table; the raw GB2312 bytes are preserved
  /// verbatim in [YimatongCardSnapshot.accNameGb2312Base64] for offline encoding.
  static YimatongCardSnapshot? decode(
    String qrText, {
    int clientCode = defaultClientCode,
    String? knownName,
  }) {
    final container = _parseContainer(qrText);
    if (container == null) {
      return null;
    }

    final hex = container.hex;
    final crcGiven = container.crc;
    final crcCalc = crc16(_asciiBytes(hex));

    final ct = _hexToBytes(hex);
    if (ct == null || ct.isEmpty || ct.length % 8 != 0) {
      return null;
    }

    final pair = splitClientCode(clientCode);
    final key = deriveKey(pair.clientId, pair.agentId);
    final pt = _Des3Ecb.decrypt(key, ct);

    var end = pt.length;
    while (end > 0) {
      final b = pt[end - 1];
      if (b == 0x00 || b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D) {
        end--;
      } else {
        break;
      }
    }
    final trimmed = pt.sublist(0, end);
    final fields = _splitCsvBytes(trimmed);
    while (fields.isNotEmpty && fields.last.isEmpty) {
      fields.removeLast();
    }
    if (fields.length < 11) {
      return null;
    }

    String asciiField(int index) => String.fromCharCodes(fields[index]).trim();

    final digitsOnly = RegExp(r'^\d+$');
    for (var i = 0; i < 5; i++) {
      if (!digitsOnly.hasMatch(asciiField(i))) {
        return null;
      }
    }
    final percode = asciiField(7);
    if (!RegExp(r'^[0-9A-Za-z_\-]{1,30}$').hasMatch(percode)) {
      return null;
    }
    final timeStr = asciiField(10);
    if (!RegExp(r'^\d{10}$').hasMatch(timeStr) &&
        !RegExp(r'^\d{12}$').hasMatch(timeStr)) {
      return null;
    }

    final version = int.parse(asciiField(0));
    final type = int.parse(asciiField(1));
    final agentId = int.parse(asciiField(2));
    final clientId = int.parse(asciiField(3));
    final accNum = asciiField(4);
    final cardSid = asciiField(5);
    final rawNameBytes = fields[6];
    final authNum = asciiField(8);
    final cardAccNum = asciiField(9);
    final unixTime = int.parse(timeStr);
    final flag = fields.length > 11 ? (int.tryParse(asciiField(11)) ?? 1) : 1;

    final resolvedName = _resolveName(rawNameBytes, knownName);

    return YimatongCardSnapshot(
      version: version,
      type: type,
      agentId: agentId,
      clientId: clientId,
      accNum: accNum,
      cardSid: cardSid,
      accName: resolvedName,
      accNameGb2312Base64: base64Encode(rawNameBytes),
      percode: percode,
      authNum: authNum,
      cardAccNum: cardAccNum,
      unixTime: unixTime,
      flag: flag,
      rawQrCode: '$hex,$crcGiven',
      crcGiven: crcGiven,
      crcCalc: crcCalc,
      derivedKeyHex: _bytesToHex(key),
      isOffline: false,
    );
  }

  /// Generates a fresh offline QR payload from a cached [snapshot].
  ///
  /// Uses the current Unix timestamp (seconds) for `unixtime`, and defaults
  /// `authNum` to the same Unix timestamp unless an explicit [authNum] is given
  /// (matching `Vetcard` production behavior so terminal dedup never collides).
  static YimatongCardSnapshot encodeOffline(
    YimatongCardSnapshot snapshot, {
    DateTime? now,
    String? authNum,
    bool markOffline = true,
  }) {
    final ts = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    final nextAuthNum = authNum ?? '$ts';
    final rawNameBytes = snapshot.accNameGb2312Base64.isNotEmpty
        ? base64Decode(snapshot.accNameGb2312Base64)
        : _asciiBytes(snapshot.accName);

    final prefix = _asciiBytes(
      '${snapshot.version},${snapshot.type},${snapshot.agentId},'
      '${snapshot.clientId},${snapshot.accNum},${snapshot.cardSid},',
    );
    final suffix = _asciiBytes(
      ',${snapshot.percode},$nextAuthNum,${snapshot.cardAccNum},'
      '$ts,${snapshot.flag},',
    );

    final plain = Uint8List(
      prefix.length + rawNameBytes.length + suffix.length,
    );
    plain.setRange(0, prefix.length, prefix);
    plain.setRange(
      prefix.length,
      prefix.length + rawNameBytes.length,
      rawNameBytes,
    );
    plain.setRange(prefix.length + rawNameBytes.length, plain.length, suffix);

    final padLen = 8 - (plain.length % 8);
    final padded = Uint8List(plain.length + padLen);
    padded.setRange(0, plain.length, plain);

    final key = deriveKey(snapshot.clientId, snapshot.agentId);
    final ct = _Des3Ecb.encrypt(key, padded);
    final hex = _bytesToHex(ct);
    final crc = crc16(_asciiBytes(hex));
    final qrCode = '$hex,$crc';

    return snapshot.copyWith(
      authNum: nextAuthNum,
      unixTime: ts,
      rawQrCode: qrCode,
      crcGiven: crc,
      crcCalc: crc,
      isOffline: markOffline,
    );
  }

  static ({String hex, int crc})? _parseContainer(String text) {
    var source = text.trim();
    if (source.isEmpty) {
      return null;
    }
    if (!source.contains('code=') &&
        source.length > 16 &&
        RegExp(r'^[A-Za-z0-9+/=\s]+$').hasMatch(source)) {
      try {
        final decoded = String.fromCharCodes(
          base64Decode(source.replaceAll(RegExp(r'\s+'), '')),
        );
        if (decoded.contains('code=')) {
          source = decoded;
        }
      } catch (_) {
        // Not a base64 wrapper; keep original text.
      }
    }

    final codeMatch = RegExp(r'code=([0-9A-Fa-f]+)\s*,\s*(\d+)')
        .firstMatch(source);
    if (codeMatch != null) {
      final crc = int.tryParse(codeMatch.group(2)!);
      if (crc != null) {
        return (hex: codeMatch.group(1)!.toUpperCase(), crc: crc);
      }
    }

    final plainMatch = RegExp(r'([0-9A-Fa-f]{16,})\s*,\s*(\d+)')
        .firstMatch(source);
    if (plainMatch != null) {
      final crc = int.tryParse(plainMatch.group(2)!);
      if (crc != null) {
        return (hex: plainMatch.group(1)!.toUpperCase(), crc: crc);
      }
    }
    return null;
  }

  static String _resolveName(Uint8List rawBytes, String? knownName) {
    final trimmedKnown = knownName?.trim() ?? '';
    if (trimmedKnown.isNotEmpty) {
      return trimmedKnown;
    }
    final isAscii = rawBytes.every((b) => b >= 0x20 && b < 0x7F);
    if (isAscii) {
      return String.fromCharCodes(rawBytes).trim();
    }
    return utf8.decode(rawBytes, allowMalformed: true).trim();
  }

  static List<Uint8List> _splitCsvBytes(Uint8List data) {
    final parts = <Uint8List>[];
    var start = 0;
    for (var i = 0; i < data.length; i++) {
      if (data[i] == 0x2C) {
        parts.add(Uint8List.sublistView(data, start, i));
        start = i + 1;
      }
    }
    parts.add(Uint8List.sublistView(data, start));
    return parts;
  }

  static Uint8List _asciiBytes(String text) {
    final out = Uint8List(text.length);
    for (var i = 0; i < text.length; i++) {
      out[i] = text.codeUnitAt(i) & 0xFF;
    }
    return out;
  }

  static Uint8List? _hexToBytes(String hex) {
    if (hex.length.isOdd) {
      return null;
    }
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      final byte = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
      if (byte == null) {
        return null;
      }
      out[i] = byte;
    }
    return out;
  }

  static String _bytesToHex(Uint8List bytes) {
    final buf = StringBuffer();
    for (final b in bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0').toUpperCase());
    }
    return buf.toString();
  }
}

/// Pure-Dart 3DES-EDE (ECB, NoPadding) implementation safe on VM and Web JS.
class _Des3Ecb {
  static final List<int> _ip = _buildIp();
  static final List<int> _fp = _buildFp();
  static final List<int> _e = _buildExpansion();
  static final List<int> _pc1 = _buildPc1();

  static const _pHex =
      '0f0613141c0b1b10000e161904111e090107170d1f1a0208120c1d05150a0318';
  static final List<int> _p = _decodeZeroBasedHex(_pHex);

  static const _pc2Hex =
      '0d100a170004021b0e05140916120b0319070f061a130c01'
      '28331e242e361d27322c202f2b30263721342d2931231c1f';
  static final List<int> _pc2 = _decodeZeroBasedHex(_pc2Hex);

  static const _shifts = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1];

  // Compact 4-bit hex encodings of the eight FIPS 46-3 substitution boxes.
  static const _sHex = [
    'e4d12fb83a6c59070f74e2d1a6cb953841e8d62bfc973a50fc8249175b3ea06d',
    'f18e6b34972dc05a3d47f28ec01a69b50e7ba4d158c6932fd8a13f42b67c05e9',
    'a09e63f51dc7b428d709346a285ecbf1d6498f30b12c5ae71ad069874fe3b52c',
    '7de3069a1285bc4fd8b56f03472c1ae9a690cb7df13e52843f06a1d8945bc72e',
    '2c417ab6853fd0e9eb2c47d150fa3986421bad78f9c5630eb8c71e2d6f09a453',
    'c1af92680d34e75baf427c9561de0b389ef528c3704a1db6432c95fabe17608d',
    '4b2ef08d3c975a61d0b7491ae35c2f8614bdc37eaf6805926bd814a7950fe23c',
    'd2846fb1a93e50c71fd8a374c56b0e927b419ce206adf35821e74a8dfc90356b',
  ];

  static final List<Uint8List> _sBoxes = _decodeSBoxes();

  static List<int> _buildIp() {
    final table = List<int>.filled(64, 0);
    for (var i = 0; i < 64; i++) {
      final col = i < 32 ? ((i ~/ 8) * 2 + 1) : (((i - 32) ~/ 8) * 2);
      final row = 7 - (i % 8);
      table[i] = row * 8 + col;
    }
    return table;
  }

  static List<int> _buildFp() {
    final table = List<int>.filled(64, 0);
    for (var i = 0; i < 64; i++) {
      table[_ip[i]] = i;
    }
    return table;
  }

  static List<int> _buildExpansion() {
    final table = List<int>.filled(48, 0);
    for (var g = 0; g < 8; g++) {
      final base = g * 4;
      table[g * 6 + 0] = (base + 31) % 32;
      table[g * 6 + 1] = base;
      table[g * 6 + 2] = base + 1;
      table[g * 6 + 3] = base + 2;
      table[g * 6 + 4] = base + 3;
      table[g * 6 + 5] = (base + 4) % 32;
    }
    return table;
  }

  static List<int> _buildPc1() {
    final table = <int>[];
    for (var bit = 0; bit < 4; bit++) {
      for (var byte = 7; byte >= 0; byte--) {
        if (bit == 3 && byte < 4) {
          break;
        }
        table.add(byte * 8 + bit);
      }
    }
    for (var bit = 6; bit >= 4; bit--) {
      for (var byte = 7; byte >= 0; byte--) {
        table.add(byte * 8 + bit);
      }
    }
    for (var byte = 3; byte >= 0; byte--) {
      table.add(byte * 8 + 3);
    }
    return table;
  }

  static List<int> _decodeZeroBasedHex(String hex) {
    final out = List<int>.filled(hex.length ~/ 2, 0);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static List<Uint8List> _decodeSBoxes() {
    return [
      for (final hex in _sHex)
        Uint8List.fromList([
          for (var i = 0; i < 64; i++) int.parse(hex[i], radix: 16),
        ]),
    ];
  }

  static int _bitAt(Uint8List buf, int pos0) =>
      (buf[pos0 >> 3] >> (7 - (pos0 & 7))) & 1;

  static List<Uint8List> _keySchedule(Uint8List key8) {
    var c = 0;
    var d = 0;
    for (var i = 0; i < 28; i++) {
      c = ((c << 1) | _bitAt(key8, _pc1[i])) & 0x0FFFFFFF;
    }
    for (var i = 0; i < 28; i++) {
      d = ((d << 1) | _bitAt(key8, _pc1[i + 28])) & 0x0FFFFFFF;
    }

    final subs = <Uint8List>[];
    for (var round = 0; round < 16; round++) {
      final sh = _shifts[round];
      c = ((c << sh) | (c >>> (28 - sh))) & 0x0FFFFFFF;
      d = ((d << sh) | (d >>> (28 - sh))) & 0x0FFFFFFF;
      final sub = Uint8List(48);
      for (var i = 0; i < 48; i++) {
        final p = _pc2[i];
        sub[i] = p < 28 ? ((c >>> (27 - p)) & 1) : ((d >>> (55 - p)) & 1);
      }
      subs.add(sub);
    }
    return subs;
  }

  static void _desBlock(
    List<Uint8List> subkeys,
    Uint8List input,
    Uint8List out,
    bool decrypt,
  ) {
    var left = 0;
    var right = 0;
    for (var i = 0; i < 32; i++) {
      left = ((left << 1) | _bitAt(input, _ip[i])) & 0xFFFFFFFF;
    }
    for (var i = 32; i < 64; i++) {
      right = ((right << 1) | _bitAt(input, _ip[i])) & 0xFFFFFFFF;
    }

    for (var round = 0; round < 16; round++) {
      final sub = subkeys[decrypt ? 15 - round : round];
      var sOut = 0;
      for (var box = 0; box < 8; box++) {
        var six = 0;
        for (var k = 0; k < 6; k++) {
          final idx = box * 6 + k;
          final rBit = (right >>> (31 - _e[idx])) & 1;
          six = (six << 1) | (rBit ^ sub[idx]);
        }
        final row = ((six & 0x20) >> 4) | (six & 1);
        final col = (six >> 1) & 0x0F;
        sOut = ((sOut << 4) | _sBoxes[box][row * 16 + col]) & 0xFFFFFFFF;
      }

      var f = 0;
      for (var i = 0; i < 32; i++) {
        f = ((f << 1) | ((sOut >>> (31 - _p[i])) & 1)) & 0xFFFFFFFF;
      }

      final nextRight = (left ^ f) & 0xFFFFFFFF;
      left = right;
      right = nextRight;
    }

    final pre = Uint8List(8);
    for (var i = 0; i < 32; i++) {
      if (((right >>> (31 - i)) & 1) != 0) {
        pre[i >> 3] |= 1 << (7 - (i & 7));
      }
      if (((left >>> (31 - i)) & 1) != 0) {
        pre[(i + 32) >> 3] |= 1 << (7 - (i & 7));
      }
    }

    out.fillRange(0, 8, 0);
    for (var i = 0; i < 64; i++) {
      if (_bitAt(pre, _fp[i]) != 0) {
        out[i >> 3] |= 1 << (7 - (i & 7));
      }
    }
  }

  static Uint8List encrypt(Uint8List key24, Uint8List data) =>
      _crypt(key24, data, decrypt: false);

  static Uint8List decrypt(Uint8List key24, Uint8List data) =>
      _crypt(key24, data, decrypt: true);

  static Uint8List _crypt(
    Uint8List key24,
    Uint8List data, {
    required bool decrypt,
  }) {
    if (key24.length != 24) {
      throw ArgumentError('3DES key must be 24 bytes');
    }
    if (data.length % 8 != 0) {
      throw ArgumentError('3DES ECB input must be a multiple of 8 bytes');
    }

    final k1 = _keySchedule(Uint8List.sublistView(key24, 0, 8));
    final k2 = _keySchedule(Uint8List.sublistView(key24, 8, 16));
    final k3 = _keySchedule(Uint8List.sublistView(key24, 16, 24));

    final out = Uint8List(data.length);
    final tmp = Uint8List(8);
    final stages = decrypt
        ? [(k3, true), (k2, false), (k1, true)]
        : [(k1, false), (k2, true), (k3, false)];

    for (var offset = 0; offset < data.length; offset += 8) {
      var block = Uint8List.sublistView(data, offset, offset + 8);
      for (final (subkeys, isDec) in stages) {
        _desBlock(subkeys, block, tmp, isDec);
        block = Uint8List.fromList(tmp);
      }
      out.setRange(offset, offset + 8, block);
    }
    return out;
  }
}
