import 'dart:convert';
import 'dart:typed_data';

///
/// Encode objects to bencoding format bytes;
///
/// This method comes from https://github.com/benjreinhart/bencode-js , just transfer JS to Dart
Uint8List? encode(dynamic data, [dynamic buffer, int offset=0]) {
  if (data == null) return null;
  return _Encode(data, buffer, offset).encoding();
}

class _Encode {
  int bytes = -1;
  bool floatConversionDetected = false;
  final dynamic _data;
  final dynamic _buffer;
  final int _offset;

  var buffE = Uint8List.fromList(utf8.encode('e')); // Buffer.from('e');
  var buffD = Uint8List.fromList(utf8.encode('d')); //Buffer.from('d');
  var buffL = Uint8List.fromList(utf8.encode('l')); //Buffer.from('l');

  _Encode(this._data, [this._buffer, this._offset=0]);

  Uint8List encoding() {
    var buffers = <Uint8List>[];
    Uint8List result;

    _encode(buffers, _data);
    // Sum chunk lengths once, allocate a single Uint8List, then setRange each
    // chunk at the running offset (avoids the intermediate growable List<int>
    // plus the extra Uint8List.fromList copy).
    var total = 0;
    for (var i = 0; i < buffers.length; i++) {
      total += buffers[i].length;
    }
    result = Uint8List(total);
    var offset = 0;
    for (var i = 0; i < buffers.length; i++) {
      final chunk = buffers[i];
      result.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    bytes = result.length;

    if (_buffer is Uint8List) {
      (_buffer as Uint8List).insertAll(_offset, result);
      return _buffer;
    }

    return result;
  }

  void _encode(buffers, data) {
    if (data == null) {
      return;
    }

    if (data is Uint8List) {
      buffer(buffers, data);
      return;
    }
    if (data is String) {
      string(buffers, data);
      return;
    }
    if (data is num) {
      number(buffers, data);
      return;
    }
    if (data is List) {
      list(buffers, data);
      return;
    }
    if (data is bool) {
      number(buffers, data ? 1 : 0);
      return;
    }
    if (data is Map) {
      dict(buffers, data);
      return;
    }
    // bencode.js can access ArrayBufferView and ArrayBuffer, I ignore these type:
    // case 'arraybufferview': buffer(buffers, Buffer.from(data.buffer, data.byteOffset, data.byteLength)); break;
    // case 'arraybuffer': buffer(buffers, Buffer.from(data)); break;
  }

  void buffer(buffers, Uint8List data) {
    buffers.add(Uint8List.fromList(utf8.encode('${data.length}:')));
    buffers.add(data);
  }

  void string(buffers, String data) {
    // bencode strings are *byte* strings. The whole torrent stack (DHT, peer
    // wire, trackers) carries binary data — infohashes, node ids, tokens,
    // compact peer/node info — as a Dart String built with
    // `String.fromCharCodes(bytes)`, where every code unit is a 0..255 byte.
    // Such strings MUST be emitted 1:1 (latin1): encoding them as UTF-8 would
    // expand every byte >= 0x80 into two bytes (e.g. 0x80 -> 0xC2 0x80), so a
    // 6-byte compact address would become 7 — silently corrupting the wire
    // protocol. So: when all code units fit in a byte they are written
    // verbatim; genuine Unicode text (any code unit > 0xFF) is UTF-8 encoded so
    // it is not truncated. For full control over the bytes pass a `Uint8List`.
    // Single pass: write each code unit straight into a byte buffer; the
    // moment a code unit exceeds 0xFF we have genuine Unicode text, so bail to
    // a full UTF-8 encode (which counts/expands bytes correctly). The common
    // case (byte-container Strings: infohashes, node ids, tokens) never touches
    // utf8 and avoids materializing `data.codeUnits` twice.
    final len = data.length;
    final bytes = Uint8List(len);
    var isByteString = true;
    for (var i = 0; i < len; i++) {
      final u = data.codeUnitAt(i);
      if (u > 0xFF) {
        isByteString = false;
        break;
      }
      bytes[i] = u;
    }
    final out = isByteString ? bytes : Uint8List.fromList(utf8.encode(data));
    buffers.add(Uint8List.fromList(utf8.encode('${out.length}:')));
    buffers.add(out);
  }

  void number(buffers, data) {
    buffers.add(Uint8List.fromList(utf8.encode('i${data}e')));
  }

  void dict(buffers, data) {
    buffers.add(buffD);

    var j = 0;
    dynamic k;
    var keys = (data as Map).keys.toList()..sort();
    var kl = keys.length;

    for (; j < kl; j++) {
      k = keys[j];
      if (data[k] == null) continue;
      string(buffers, k as String);
      _encode(buffers, data[k]);
    }

    buffers.add(buffE);
  }

  void list(buffers, data) {
    var i = 0;
    var c = data.length;
    buffers.add(buffL);

    for (; i < c; i++) {
      if (data[i] == null) continue;
      _encode(buffers, data[i]);
    }

    buffers.add(buffE);
  }
}

///
/// Decode bencoding format bytes to object.
///
/// This method comes from https://github.com/benjreinhart/bencode-js , just transfer JS to Dart
///
/// If don't provide string encoding , decoder won't decode the string field , just return ```Uint8List```
dynamic decode(Uint8List? data, {int? start, int? end, String? stringEncoding}) {
  if (data == null || data.isEmpty) {
    return null;
  } else {
    return _Decode(data, start: start, end: end, stringEncoding: stringEncoding)
        .next();
  }
}

class _Decode {
  static const int integerStart = 0x69; // 'i'
  static const int stringDelim = 0x3A; // ':'
  static const int dictionaryStart = 0x64; // 'd'
  static const int listStart = 0x6C; // 'l'
  static const int endOfType = 0x65; // 'e'

  /// Recursion depth guard: bencode is rarely deeply nested; this caps
  /// pathological / malicious inputs (deeply nested lists/dicts) from blowing
  /// the stack.
  static const int _maxDepth = 1000;

  int _position = 0;
  int _depth = 0;
  String? _stringEncoding;
  final Uint8List? _data;

  /// Inclusive start / exclusive end offsets into [_data]. Instead of copying
  /// the requested range up front we index into the original buffer directly.
  late final int _start;
  late final int _end;

  _Decode(this._data, {int? start, int? end, String? stringEncoding}) {
    _stringEncoding = stringEncoding?.toLowerCase();
    _start = (_data != null && start != null) ? start : 0;
    _end = (_data != null && end != null) ? end : (_data?.length ?? 0);
    _position = _start;
  }

  int getIntFromBuffer(Uint8List buffer, int start, int end) {
    var sum = 0;
    var sign = 1;

    for (var i = start; i < end; i++) {
      var num = buffer[i];

      if (num < 58 && num >= 48) {
        sum = sum * 10 + (num - 48);
        continue;
      }

      if (i == start && num == 43) {
        // +
        continue;
      }

      if (i == start && num == 45) {
        // -
        sign = -1;
        continue;
      }

      if (num == 46) {
        // .
        // its a float. break here.
        break;
      }

      throw Exception('not a number: buffer[$i] = $num');
    }
    return sum * sign;
  }

  dynamic next() {
    if (_data == null || _end <= _start) return null;
    switch (_data![_position]) {
      case dictionaryStart:
        return dictionary();
      case listStart:
        return list();
      case integerStart:
        return integer();
      default:
        return buffer();
    }
  }

  int find(chr) {
    var i = _position;
    var c = _end;
    var d = _data!;

    while (i < c) {
      if (d[i] == chr) return i;
      i++;
    }
    throw Exception(
        'Invalid data: Missing delimiter "${String.fromCharCode(chr)}" [0x${(chr as int).toRadixString(16)}]');
  }

  Map<String, dynamic> dictionary() {
    if (++_depth > _maxDepth) {
      throw Exception('Invalid data: nesting depth exceeds $_maxDepth');
    }
    _position++;

    var dict = <String, dynamic>{};

    while (_data![_position] != endOfType) {
      var keyBuffer = buffer();
      // 这里要注意，有时候返回的key字符串用utf-8解析是会出错的
      // 比如访问某infohash是利用latin1编码的，这里用utf-8解码就会出错
      // 但是，在规范中规定几乎都要使用utf8，所以这里做一个判断，能解就接，不能接就换
      if (keyBuffer is! String) {
        try {
          keyBuffer = utf8.decode(keyBuffer);
        } catch (e) {
          keyBuffer = String.fromCharCodes(keyBuffer);
        }
      }
      dict[keyBuffer] = next();
    }

    _position++;
    _depth--;

    return dict;
  }

  List list() {
    if (++_depth > _maxDepth) {
      throw Exception('Invalid data: nesting depth exceeds $_maxDepth');
    }
    _position++;

    var lst = [];

    while (_data![_position] != endOfType) {
      lst.add(next());
    }

    _position++;
    _depth--;

    return lst;
  }

  int integer() {
    var end = find(endOfType);
    var number = getIntFromBuffer(_data!, _position + 1, end);

    _position += end + 1 - _position;

    return number;
  }

  dynamic buffer() {
    var sep = find(stringDelim);
    var length = getIntFromBuffer(_data!, _position, sep);
    if (length < 0) {
      throw FormatException(
          'Invalid data: negative byte-string length $length at $sep');
    }
    var end = ++sep + length;
    if (end > _end) {
      throw FormatException('truncated bencode string at $sep: declared '
          '$length bytes, only ${_end - sep} remain');
    }

    _position = end;
    // Zero-copy view into the underlying buffer (which outlives the parse).
    // The decoder never mutates returned slices, so a view is safe and avoids
    // an O(n) copy of every byte-string — critical for the multi-MB `pieces`
    // blob. If a stringEncoding is set the bytes are decoded into a String
    // (a copy anyway), so the view is purely transient there.
    var sublist = Uint8List.sublistView(_data!, sep, end);
    var encoder =
        _stringEncoding == null ? null : Encoding.getByName(_stringEncoding);
    return encoder != null ? encoder.decode(sublist) : sublist;
  }
}
