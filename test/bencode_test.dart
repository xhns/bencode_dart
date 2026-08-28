import 'dart:convert';
import 'dart:typed_data';

import 'package:bencode_dart/bencode_dart.dart';
import 'package:test/test.dart';

/// Helpers ------------------------------------------------------------------

Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

/// Encode [value] and return the result as a UTF-8 string (only valid when the
/// payload is pure ASCII / UTF-8 text, which is the case for these helpers).
String enc(dynamic value) => utf8.decode(encode(value)!);

/// Decode a bencode literal supplied as a Dart string.
dynamic dec(String s, {String? stringEncoding}) =>
    decode(bytes(s), stringEncoding: stringEncoding);

void main() {
  group('encode - integers', () {
    test('positive', () => expect(enc(2234), 'i2234e'));
    test('zero', () => expect(enc(0), 'i0e'));
    test('negative', () => expect(enc(-2234), 'i-2234e'));
    test('large (>32 bit)', () => expect(enc(2222222222), 'i2222222222e'));
    test('bool true encodes as i1e', () => expect(enc(true), 'i1e'));
    test('bool false encodes as i0e', () => expect(enc(false), 'i0e'));
  });

  group('encode - strings', () {
    test('ascii string', () => expect(enc('omg hay thurrr'), '14:omg hay thurrr'));
    test('empty string', () => expect(enc(''), '0:'));
    test('string with colon', () => expect(enc('0.0.0.0:3000'), '12:0.0.0.0:3000'));
    test('utf-8 multibyte length prefix counts bytes, not code units', () {
      // '中文' is 6 UTF-8 bytes -> prefix must be 6.
      final out = encode('中文')!;
      expect(out, Uint8List.fromList([...utf8.encode('6:'), ...utf8.encode('中文')]));
    });
  });

  group('encode - byte strings (Uint8List)', () {
    test('raw bytes are length-prefixed and emitted verbatim', () {
      final raw = Uint8List.fromList([0xde, 0xad, 0xbe, 0xef]);
      final out = encode(raw)!;
      expect(out, Uint8List.fromList([...utf8.encode('4:'), 0xde, 0xad, 0xbe, 0xef]));
    });
  });

  group('encode - lists', () {
    test('mixed list', () => expect(enc(['a string', 23]), 'l8:a stringi23ee'));
    test('empty list', () => expect(enc([]), 'le'));
    test('nested lists', () {
      expect(
        enc([
          ['james', 'john'],
          [
            ['jordin', 12]
          ]
        ]),
        'll5:james4:johnell6:jordini12eeee',
      );
    });
  });

  group('encode - maps', () {
    test('keys are sorted', () => expect(enc({'name': 'ben', 'age': 23}), 'd3:agei23e4:name3:bene'));
    test('empty map', () => expect(enc({}), 'de'));
    test('nested map and list', () {
      expect(
        enc({
          'people': [
            {'name': 'j', 'age': 20}
          ]
        }),
        'd6:peopleld3:agei20e4:name1:jeee',
      );
    });
    test('null values are skipped', () => expect(enc({'a': null, 'b': 1}), 'd1:bi1ee'));
  });

  group('decode - integers', () {
    test('positive', () => expect(dec('i42e'), 42));
    test('negative', () => expect(dec('i-42e'), -42));
    test('zero', () => expect(dec('i0e'), 0));
    test('large', () => expect(dec('i2222222222e'), 2222222222));
  });

  group('decode - strings', () {
    test('returns raw bytes without stringEncoding', () {
      final out = dec('10:helloworld');
      expect(out, isA<Uint8List>());
      expect(utf8.decode(out as Uint8List), 'helloworld');
    });
    test('decodes with explicit utf-8 encoding', () {
      expect(dec('10:helloworld', stringEncoding: 'utf-8'), 'helloworld');
    });
    test('string containing a colon', () {
      expect(dec('12:0.0.0.0:3000', stringEncoding: 'utf-8'), '0.0.0.0:3000');
    });
    test('empty byte string', () {
      expect(dec('0:', stringEncoding: 'utf-8'), '');
    });
  });

  group('decode - lists', () {
    test('list of strings and integers', () {
      expect(dec('l5:helloi42ee', stringEncoding: 'utf-8'), ['hello', 42]);
    });
    test('deeply nested empty lists', () {
      expect(dec('lllleeee'), [
        [
          [[]]
        ]
      ]);
    });
    test('list of empty maps', () {
      expect(dec('ldededee'), [{}, {}, {}]);
    });
  });

  group('decode - maps', () {
    test('map of strings and integers', () {
      expect(dec('d3:agei100e4:name8:the dudee', stringEncoding: 'utf-8'),
          {'age': 100, 'name': 'the dude'});
    });
    test('nested maps', () {
      expect(
        dec('d3:agei100e4:infod5:email13:dude@dude.com6:numberi2488081446ee4:name8:the dudee',
            stringEncoding: 'utf-8'),
        {
          'age': 100,
          'info': {'email': 'dude@dude.com', 'number': 2488081446},
          'name': 'the dude'
        },
      );
    });
    test('empty map', () => expect(dec('de'), {}));
    test('map with list of maps', () {
      expect(
        dec('d9:locationsld7:address10:484 streeted7:address10:828 streeteee',
            stringEncoding: 'utf-8'),
        {
          'locations': [
            {'address': '484 street'},
            {'address': '828 street'}
          ]
        },
      );
    });
  });

  group('round-trip (encode then decode == identity)', () {
    test('int', () => expect(decode(encode(42)), 42));
    test('negative int', () => expect(decode(encode(-99999)), -99999));
    test('large int', () => expect(decode(encode(9007199254740991)), 9007199254740991));
    test('ascii string', () {
      expect(decode(encode('hello'), stringEncoding: 'utf-8'), 'hello');
    });
    test('utf-8 string survives a full round-trip', () {
      // Regression: the encoder previously corrupted non-ASCII strings.
      expect(decode(encode('中文'), stringEncoding: 'utf-8'), '中文');
    });
    test('list', () {
      final v = ['a', 1, 'b', 2];
      expect(decode(encode(v), stringEncoding: 'utf-8'), v);
    });
    test('map with sorted keys', () {
      final v = {'b': 2, 'a': 1, 'c': 3};
      expect(decode(encode(v), stringEncoding: 'utf-8'), v);
    });
    test('nested structure', () {
      final v = {
        'list': [1, 2, 3],
        'nested': {'x': 'y'},
        'num': 7
      };
      expect(decode(encode(v), stringEncoding: 'utf-8'), v);
    });
    test('utf-8 map keys and values round-trip', () {
      expect(decode(encode({'中文': 'значение'}), stringEncoding: 'utf-8'),
          {'中文': 'значение'});
    });
  });

  group('byte-container String (torrent-stack wire contract)', () {
    // DHT / peer / tracker code carries infohashes, node ids and tokens as
    // `String.fromCharCodes(bytes)` — every code unit is a 0..255 byte that
    // MUST be emitted 1:1. UTF-8 would expand bytes >= 0x80 and break the wire.
    test('String.fromCharCodes(bytes) is emitted 1:1, not UTF-8 expanded', () {
      final raw = Uint8List.fromList([0x12, 0x80, 0xff, 0x00, 0xab, 0x7f]);
      final asString = String.fromCharCodes(raw);
      final out = encode(asString)!;
      expect(out, Uint8List.fromList([...utf8.encode('6:'), ...raw]));
      expect(decode(out), raw); // round-trips to the same bytes
    });
    test('20-byte infohash with high bytes keeps length 20', () {
      final infohash =
          Uint8List.fromList(List.generate(20, (i) => (i * 17 + 0x80) & 0xff));
      final out = encode(String.fromCharCodes(infohash))!;
      expect(out.sublist(0, 3), utf8.encode('20:'));
      expect(out.sublist(3), infohash);
    });
    test('byte-container String inside a map value survives', () {
      final token = Uint8List.fromList([0x90, 0xa0, 0xb0, 0xc0]);
      final out = encode({'token': String.fromCharCodes(token)})!;
      expect(decode(out, stringEncoding: null), {'token': token});
    });
  });

  group('binary safety (non-ASCII / non-UTF-8 bytes)', () {
    test('arbitrary bytes survive a round-trip as a byte string', () {
      final raw = Uint8List.fromList([0x00, 0xff, 0x80, 0x7f, 0xab]);
      final out = decode(encode(raw)); // no stringEncoding -> bytes back
      expect(out, raw);
    });
    test('latin1 (non-utf8) bytes inside a map value are preserved', () {
      final raw = Uint8List.fromList([0xde, 0xad, 0xbe, 0xef]);
      final decoded = decode(encode({'k': raw})) as Map;
      expect(decoded['k'], raw);
    });
    test('non-utf8 dictionary keys fall back to fromCharCodes', () {
      // 0xff is not valid UTF-8; decoder must not throw on the key.
      final data = Uint8List.fromList([
        ...utf8.encode('d'),
        ...utf8.encode('1:'), 0xff, // 1-byte key 0xff
        ...utf8.encode('i1e'),
        ...utf8.encode('e'),
      ]);
      final m = decode(data) as Map;
      expect(m.length, 1);
      expect(m.values.single, 1);
      expect(m.keys.single, String.fromCharCode(0xff));
    });
  });

  group('start/end slicing', () {
    test('decodes only the requested slice', () {
      expect(decode(bytes('XXi42eYY'), start: 2, end: 6), 42);
    });
  });

  group('edge cases / error handling', () {
    test('decode(null) returns null', () => expect(decode(null), isNull));
    test('decode(empty) returns null', () => expect(decode(Uint8List(0)), isNull));
    test('encode(null) returns null', () => expect(encode(null), isNull));
    test('truncated integer throws', () {
      expect(() => decode(bytes('i42')), throwsException);
    });
    test('truncated byte string throws', () {
      expect(() => decode(bytes('5:ab')), throwsA(isA<FormatException>()));
    });
    test('garbage / missing delimiter throws', () {
      expect(() => decode(bytes('x')), throwsException);
    });
  });
}
