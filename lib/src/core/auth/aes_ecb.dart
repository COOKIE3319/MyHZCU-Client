import 'dart:convert';
import 'dart:typed_data';

/// Encrypts passwords for HZCU CAS using AES-ECB with PKCS7 padding.
final class CasPasswordCipher {
  CasPasswordCipher._();

  static final Uint8List _sbox = _generateSbox();

  static String encrypt(String password, String aesKey) {
    final keyBytes = Uint8List.fromList(utf8.encode(aesKey));
    if (keyBytes.length != 16 &&
        keyBytes.length != 24 &&
        keyBytes.length != 32) {
      throw ArgumentError('Invalid AES key length: ${keyBytes.length} bytes');
    }

    final plain = Uint8List.fromList(utf8.encode(password));
    final padded = _pkcs7Pad(plain, 16);
    final roundKeys = _expandKey(keyBytes);
    final rounds = (keyBytes.length ~/ 4) + 6;
    final output = Uint8List(padded.length);

    for (var offset = 0; offset < padded.length; offset += 16) {
      final block = _encryptBlock(
        padded.sublist(offset, offset + 16),
        roundKeys,
        rounds,
      );
      output.setRange(offset, offset + 16, block);
    }

    return base64Encode(output);
  }

  static Uint8List _pkcs7Pad(Uint8List data, int blockSize) {
    final padLen = blockSize - (data.length % blockSize);
    final padded = Uint8List(data.length + padLen);
    padded.setRange(0, data.length, data);
    padded.fillRange(data.length, padded.length, padLen);
    return padded;
  }

  static int _gfMul(int a, int b) {
    var result = 0;
    var x = a;
    var y = b;
    for (var i = 0; i < 8; i++) {
      if ((y & 1) != 0) {
        result ^= x;
      }
      final carry = (x & 0x80) != 0;
      x = (x << 1) & 0xff;
      if (carry) {
        x ^= 0x1b;
      }
      y >>= 1;
    }
    return result;
  }

  static int _gfInverse(int value) {
    if (value == 0) {
      return 0;
    }
    var acc = 1;
    var base = value;
    var exp = 254;
    while (exp > 0) {
      if ((exp & 1) != 0) {
        acc = _gfMul(acc, base);
      }
      base = _gfMul(base, base);
      exp >>= 1;
    }
    return acc;
  }

  static int _rotl8(int byte, int shift) {
    return ((byte << shift) | (byte >> (8 - shift))) & 0xff;
  }

  static Uint8List _generateSbox() {
    final table = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      final inv = _gfInverse(i);
      table[i] =
          inv ^
          _rotl8(inv, 1) ^
          _rotl8(inv, 2) ^
          _rotl8(inv, 3) ^
          _rotl8(inv, 4) ^
          0x63;
    }
    return table;
  }

  static Uint8List _expandKey(Uint8List key) {
    final nk = key.length ~/ 4;
    final nr = nk + 6;
    final totalBytes = 16 * (nr + 1);
    final expanded = Uint8List(totalBytes);
    expanded.setRange(0, key.length, key);

    var rcon = 1;
    var pos = key.length;
    final temp = Uint8List(4);

    while (pos < totalBytes) {
      for (var i = 0; i < 4; i++) {
        temp[i] = expanded[pos - 4 + i];
      }
      final wordIndex = pos ~/ 4;
      if (wordIndex % nk == 0) {
        final first = temp[0];
        temp[0] = _sbox[temp[1]] ^ rcon;
        temp[1] = _sbox[temp[2]];
        temp[2] = _sbox[temp[3]];
        temp[3] = _sbox[first];
        rcon = _gfMul(rcon, 2);
      } else if (nk > 6 && wordIndex % nk == 4) {
        for (var i = 0; i < 4; i++) {
          temp[i] = _sbox[temp[i]];
        }
      }
      for (var i = 0; i < 4; i++) {
        expanded[pos] = expanded[pos - key.length] ^ temp[i];
        pos++;
      }
    }
    return expanded;
  }

  static Uint8List _encryptBlock(
    Uint8List input,
    Uint8List roundKeys,
    int rounds,
  ) {
    final state = Uint8List.fromList(input);
    _addRoundKey(state, roundKeys, 0);

    for (var round = 1; round < rounds; round++) {
      _subBytes(state);
      _shiftRows(state);
      _mixColumns(state);
      _addRoundKey(state, roundKeys, round * 16);
    }

    _subBytes(state);
    _shiftRows(state);
    _addRoundKey(state, roundKeys, rounds * 16);
    return state;
  }

  static void _addRoundKey(Uint8List state, Uint8List roundKeys, int offset) {
    for (var i = 0; i < 16; i++) {
      state[i] ^= roundKeys[offset + i];
    }
  }

  static void _subBytes(Uint8List state) {
    for (var i = 0; i < 16; i++) {
      state[i] = _sbox[state[i]];
    }
  }

  static void _shiftRows(Uint8List s) {
    // Row 1: shift left by 1
    var tmp = s[1];
    s[1] = s[5];
    s[5] = s[9];
    s[9] = s[13];
    s[13] = tmp;

    // Row 2: shift left by 2
    tmp = s[2];
    s[2] = s[10];
    s[10] = tmp;
    tmp = s[6];
    s[6] = s[14];
    s[14] = tmp;

    // Row 3: shift left by 3 (right by 1)
    tmp = s[15];
    s[15] = s[11];
    s[11] = s[7];
    s[7] = s[3];
    s[3] = tmp;
  }

  static void _mixColumns(Uint8List s) {
    for (var c = 0; c < 4; c++) {
      final i = c * 4;
      final a0 = s[i];
      final a1 = s[i + 1];
      final a2 = s[i + 2];
      final a3 = s[i + 3];

      s[i] = _gfMul(a0, 2) ^ _gfMul(a1, 3) ^ a2 ^ a3;
      s[i + 1] = a0 ^ _gfMul(a1, 2) ^ _gfMul(a2, 3) ^ a3;
      s[i + 2] = a0 ^ a1 ^ _gfMul(a2, 2) ^ _gfMul(a3, 3);
      s[i + 3] = _gfMul(a0, 3) ^ a1 ^ a2 ^ _gfMul(a3, 2);
    }
  }
}
