import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bencode_dart/bencode_dart.dart';
import 'package:test/test.dart';

/// Regression fixture for the audiobooks-app crash reported on "переиндексация
/// книги" href 6707770:
///
///   RangeError (end): Invalid value: Not in inclusive range 1431..16262: 34851
///
/// Root cause (diagnosed 2026-08-28, see DIAGNOSIS notes in the task): the
/// .torrent file served by abooks.simsite.ru for this href is itself
/// truncated on the server/tracker side — 16262 bytes on disk instead of the
/// ~34861 the bencode metadata calls for. `info.pieces` is declared as
/// 33420 bytes (== 1671 pieces * 20 == ceil(437939718 / 262144) piece
/// hashes — i.e. the *declared* length is internally consistent with the
/// rest of the torrent, not itself corrupt), but only 14831 bytes remain in
/// the buffer after the length prefix. This is NOT a bencode_dart bug in the
/// sense of "wrong decode" — decoding truncated input SHOULD fail. It IS a
/// bencode_dart robustness/ergonomics defect: `_Decode.buffer()`
/// (lib/src/bencode_base.dart) computes `end = ++sep + length` and hands it
/// straight to `Uint8List.sublistView(_data, sep, end)` (line 334) with no
/// bounds check against the buffer/slice end. That makes `sublistView` throw
/// a raw `RangeError` (a Dart `Error`, not `Exception`) with a low-level,
/// caller-unfriendly message, instead of the descriptive, catchable decode
/// exception this file uses everywhere else for malformed input (see
/// `find()` and the depth guards in `dictionary()`/`list()`, which throw
/// plain `Exception('Invalid data: ...')`).
///
/// The existing test in bencode_test.dart ("truncated byte string throws")
/// already documents+accepts today's behavior (`throwsA(isA<Error>())`).
/// The tests below are RED on purpose: they assert the behavior a caller
/// actually wants (a descriptive, catchable decode error identifying the
/// truncated field), which the current implementation does not provide.
void main() {
  group('truncated bencode string — desired vs. actual (href 6707770)', () {
    test('minimal synthetic repro: declared string length overruns buffer', () {
      // d 4:info d 6:pieces 40: <only 11 bytes follow> e e
      // 'pieces' claims 40 bytes but only 11 remain -> same shape as the
      // real file (declared length > remaining buffer, not piece-aligned).
      final data = Uint8List.fromList(
          utf8.encode('d4:infod6:pieces40:1234567890ee'));

      // What actually happens today: an uncaught, low-level RangeError.
      expect(() => decode(data), throwsA(isA<RangeError>()));

      // What SHOULD happen: a descriptive, catchable decode exception that
      // names the problem, so callers (torrent_model/torrent_task/app) can
      // tell "malformed/corrupt input" apart from an internal bug and log
      // something a human can act on. This is the fix being proposed —
      // currently FAILS.
      expect(
        () => decode(data),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('truncated'))),
        reason: 'bencode_dart currently throws Uint8List RangeError from '
            'Uint8List.sublistView inside _Decode.buffer() '
            '(lib/src/bencode_base.dart) instead of a descriptive, '
            'catchable decode exception. Add a bounds check before the '
            'sublistView call: if (end > _end) throw FormatException(...).',
      );
    });

    test('real corrupted file (test/fixtures/href-6707770-truncated.torrent) '
        'reproduces the exact production stack trace', () {
      final file = File('test/fixtures/href-6707770-truncated.torrent');
      if (!file.existsSync()) {
        // Fixture is diagnostic-only and not meant to be pushed; skip
        // gracefully if it's missing rather than failing CI on its absence.
        markTestSkipped('fixture not present');
        return;
      }
      final bytes = file.readAsBytesSync();
      expect(bytes.length, 16262,
          reason: 'sanity check: this is the truncated file actually '
              'served by abooks.simsite.ru for href 6707770 at the time '
              'of diagnosis (Content-Length matched — not a download '
              'truncation).');

      // Today: raw RangeError, same numbers as the user-reported crash.
      expect(
        () => decode(bytes),
        throwsA(isA<RangeError>().having(
          (e) => e.toString(),
          'toString()',
          allOf(contains('1431'), contains('16262'), contains('34851')),
        )),
      );

      // Desired: a descriptive decode exception instead — currently FAILS.
      expect(
        () => decode(bytes),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('truncated'))),
        reason: 'Same fix as above: bound-check `end` against the buffer '
            'in _Decode.buffer() before slicing.',
      );
    });
  });
}
