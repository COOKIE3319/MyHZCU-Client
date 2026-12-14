import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Pure-Dart SHA-256, SHA-512 (32-bit pair math, safe on VM & Web JS),
/// and `cjgl`/`cjh52` API request header signing (`X-BD`, `X-XW`, `X-QW`).
final class CjglCrypto {
  CjglCrypto._();

  static const _signSecret = r'$4holys**t';
  static const _nonceChars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

  /// Builds the complete authenticated + signed headers required by
  /// `https://cjh52.hzcu.edu.cn/dapi/v2/...` endpoints.
  static Map<String, String> buildSignedHeaders({
    required String path,
    required String bodyJson,
    String? token,
    String appCode = '6',
    String platform = 'H5',
    String lang = 'zh-CN',
    int? timestampMs,
    String? nonce,
  }) {
    final ts = '${timestampMs ?? DateTime.now().millisecondsSinceEpoch}';
    final xBd = nonce ?? _randomNonce(16);
    final bodyHash = sha256Hex(utf8.encode(bodyJson));
    final slice = xBd.length >= 11 ? xBd.substring(3, 11) : xBd;
    final xQw = sha512Hex(
      utf8.encode('$_signSecret$appCode$bodyHash$slice$ts$path'),
    );

    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      'App-Code': appCode,
      'platform': platform,
      'lang': lang,
      'X-BD': xBd,
      'X-XW': ts,
      'X-QW': xQw,
    };
  }

  static String _randomNonce(int length) {
    final rng = math.Random.secure();
    final buf = StringBuffer();
    for (var i = 0; i < length; i++) {
      buf.write(_nonceChars[rng.nextInt(_nonceChars.length)]);
    }
    return buf.toString();
  }

  /// Lowercase hex SHA-256 digest.
  static String sha256Hex(List<int> input) {
    final digest = _sha256(Uint8List.fromList(input));
    return _toHex(digest);
  }

  /// Lowercase hex SHA-512 digest (uses 32-bit half-word arithmetic for Web safety).
  static String sha512Hex(List<int> input) {
    final digest = _sha512(Uint8List.fromList(input));
    return _toHex(digest);
  }

  static String _toHex(Uint8List bytes) {
    final buf = StringBuffer();
    for (final b in bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  // -------------------- SHA-256 --------------------

  static final List<int> _sha256Init = _computePrimesFrac32(8, 1 / 2);
  static final List<int> _sha256K = _computePrimesFrac32(64, 1 / 3);

  static List<int> _firstPrimes(int count) {
    final primes = <int>[];
    var candidate = 2;
    while (primes.length < count) {
      var isPrime = true;
      for (var d = 2; d * d <= candidate; d++) {
        if (candidate % d == 0) {
          isPrime = false;
          break;
        }
      }
      if (isPrime) {
        primes.add(candidate);
      }
      candidate++;
    }
    return primes;
  }

  static List<int> _computePrimesFrac32(int count, double power) {
    return [
      for (final p in _firstPrimes(count))
        ((math.pow(p, power) - math.pow(p, power).floor()) * 4294967296.0)
                .floor() &
            0xFFFFFFFF,
    ];
  }

  static int _rotr32(int x, int n) =>
      ((x >>> n) | (x << (32 - n))) & 0xFFFFFFFF;

  static Uint8List _sha256(Uint8List data) {
    final bitLen = data.length * 8;
    final totalLen = ((data.length + 9 + 63) ~/ 64) * 64;
    final msg = Uint8List(totalLen);
    msg.setRange(0, data.length, data);
    msg[data.length] = 0x80;
    final bd = ByteData.sublistView(msg);
    bd.setUint32(totalLen - 8, (bitLen ~/ 4294967296) & 0xFFFFFFFF);
    bd.setUint32(totalLen - 4, bitLen & 0xFFFFFFFF);

    var h0 = _sha256Init[0];
    var h1 = _sha256Init[1];
    var h2 = _sha256Init[2];
    var h3 = _sha256Init[3];
    var h4 = _sha256Init[4];
    var h5 = _sha256Init[5];
    var h6 = _sha256Init[6];
    var h7 = _sha256Init[7];

    final w = Uint32List(64);
    for (var offset = 0; offset < totalLen; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final s0 =
            _rotr32(w[i - 15], 7) ^ _rotr32(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 =
            _rotr32(w[i - 2], 17) ^ _rotr32(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i++) {
        final s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
        final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
        final temp1 = (h + s1 + ch + _sha256K[i] + w[i]) & 0xFFFFFFFF;
        final s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xFFFFFFFF;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xFFFFFFFF;
      }

      h0 = (h0 + a) & 0xFFFFFFFF;
      h1 = (h1 + b) & 0xFFFFFFFF;
      h2 = (h2 + c) & 0xFFFFFFFF;
      h3 = (h3 + d) & 0xFFFFFFFF;
      h4 = (h4 + e) & 0xFFFFFFFF;
      h5 = (h5 + f) & 0xFFFFFFFF;
      h6 = (h6 + g) & 0xFFFFFFFF;
      h7 = (h7 + h) & 0xFFFFFFFF;
    }

    final out = Uint8List(32);
    final outBd = ByteData.sublistView(out);
    final words = [h0, h1, h2, h3, h4, h5, h6, h7];
    for (var i = 0; i < 8; i++) {
      outBd.setUint32(i * 4, words[i]);
    }
    return out;
  }

  // -------------------- SHA-512 (32-bit pair math) --------------------
  // Computed dynamically using BigInt integer roots of the first 80 primes
  // so constants are exact to 64 bits on both Dart VM and Web JS.

  static final List<_U64> _sha512Init = _computePrimesFrac64(8, cube: false);
  static final List<_U64> _sha512K = _computePrimesFrac64(80, cube: true);

  static List<_U64> _computePrimesFrac64(int count, {required bool cube}) {
    final shift = BigInt.one << 64;
    final mask32 = BigInt.from(0xFFFFFFFF);
    final result = <_U64>[];
    for (final p in _firstPrimes(count)) {
      // Find integer root of (p * 2^(64 * deg)) via Newton's method.
      final deg = cube ? 3 : 2;
      final scaled = BigInt.from(p) << (64 * deg);
      var x = BigInt.one << (64 + (p.bitLength + deg - 1) ~/ deg);
      while (true) {
        final next = cube
            ? (x * BigInt.two + scaled ~/ (x * x)) ~/ BigInt.from(3)
            : (x + scaled ~/ x) >> 1;
        if (next >= x) {
          break;
        }
        x = next;
      }
      final frac = x % shift;
      final hi = ((frac >> 32) & mask32).toInt();
      final lo = (frac & mask32).toInt();
      result.add(_U64(hi, lo));
    }
    return result;
  }

  static Uint8List _sha512(Uint8List data) {
    final bitLen = data.length * 8;
    final totalLen = ((data.length + 17 + 127) ~/ 128) * 128;
    final msg = Uint8List(totalLen);
    msg.setRange(0, data.length, data);
    msg[data.length] = 0x80;
    final bd = ByteData.sublistView(msg);
    bd.setUint32(totalLen - 8, (bitLen ~/ 4294967296) & 0xFFFFFFFF);
    bd.setUint32(totalLen - 4, bitLen & 0xFFFFFFFF);

    final h = List<_U64>.from(_sha512Init);
    final w = List<_U64>.filled(80, _U64.zero);

    for (var offset = 0; offset < totalLen; offset += 128) {
      for (var i = 0; i < 16; i++) {
        w[i] = _U64(
          bd.getUint32(offset + i * 8),
          bd.getUint32(offset + i * 8 + 4),
        );
      }
      for (var i = 16; i < 80; i++) {
        final w15 = w[i - 15];
        final s0 = w15.rotr(1).xor(w15.rotr(8)).xor(w15.shr(7));
        final w2 = w[i - 2];
        final s1 = w2.rotr(19).xor(w2.rotr(61)).xor(w2.shr(6));
        w[i] = w[i - 16].add(s0).add(w[i - 7]).add(s1);
      }

      var a = h[0];
      var b = h[1];
      var c = h[2];
      var d = h[3];
      var e = h[4];
      var f = h[5];
      var g = h[6];
      var hh = h[7];

      for (var i = 0; i < 80; i++) {
        final s1 = e.rotr(14).xor(e.rotr(18)).xor(e.rotr(41));
        final ch = e.and(f).xor(e.not().and(g));
        final temp1 = hh.add(s1).add(ch).add(_sha512K[i]).add(w[i]);
        final s0 = a.rotr(28).xor(a.rotr(34)).xor(a.rotr(39));
        final maj = a.and(b).xor(a.and(c)).xor(b.and(c));
        final temp2 = s0.add(maj);

        hh = g;
        g = f;
        f = e;
        e = d.add(temp1);
        d = c;
        c = b;
        b = a;
        a = temp1.add(temp2);
      }

      h[0] = h[0].add(a);
      h[1] = h[1].add(b);
      h[2] = h[2].add(c);
      h[3] = h[3].add(d);
      h[4] = h[4].add(e);
      h[5] = h[5].add(f);
      h[6] = h[6].add(g);
      h[7] = h[7].add(hh);
    }

    final out = Uint8List(64);
    final outBd = ByteData.sublistView(out);
    for (var i = 0; i < 8; i++) {
      outBd.setUint32(i * 8, h[i].hi);
      outBd.setUint32(i * 8 + 4, h[i].lo);
    }
    return out;
  }
}

class _U64 {
  const _U64(this.hi, this.lo);

  static const zero = _U64(0, 0);

  final int hi;
  final int lo;

  _U64 add(_U64 other) {
    final loSum = lo + other.lo;
    final carry = loSum > 0xFFFFFFFF ? 1 : 0;
    final hiSum = (hi + other.hi + carry) & 0xFFFFFFFF;
    return _U64(hiSum, loSum & 0xFFFFFFFF);
  }

  _U64 xor(_U64 other) => _U64(hi ^ other.hi, lo ^ other.lo);
  _U64 and(_U64 other) => _U64(hi & other.hi, lo & other.lo);
  _U64 not() => _U64((~hi) & 0xFFFFFFFF, (~lo) & 0xFFFFFFFF);

  _U64 rotr(int n) {
    if (n == 0) {
      return this;
    }
    if (n < 32) {
      return _U64(
        ((hi >>> n) | (lo << (32 - n))) & 0xFFFFFFFF,
        ((lo >>> n) | (hi << (32 - n))) & 0xFFFFFFFF,
      );
    }
    final m = n - 32;
    if (m == 0) {
      return _U64(lo, hi);
    }
    return _U64(
      ((lo >>> m) | (hi << (32 - m))) & 0xFFFFFFFF,
      ((hi >>> m) | (lo << (32 - m))) & 0xFFFFFFFF,
    );
  }

  _U64 shr(int n) {
    if (n == 0) {
      return this;
    }
    if (n < 32) {
      return _U64(
        (hi >>> n) & 0xFFFFFFFF,
        ((lo >>> n) | (hi << (32 - n))) & 0xFFFFFFFF,
      );
    }
    return _U64(0, (hi >>> (n - 32)) & 0xFFFFFFFF);
  }
}
