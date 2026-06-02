## 1.0.0

- Initial version

## 1.0.1
- Change Readme and add example

## 1.0.2
- Fix string encoding error

## 1.1.0
- Migrate to Dart 3 (SDK constraint `>=3.0.0 <4.0.0`).
- Switch lints to `package:lints/recommended.yaml`; clear all analyzer
  issues (`dart analyze --fatal-infos` is clean) without changing the public API.
- Fix `String` encoding while preserving the byte-string wire contract the
  torrent stack relies on. bencode strings are byte strings, and DHT / peer /
  tracker code carries binary (infohashes, node ids, tokens, compact peer info)
  as `String.fromCharCodes(bytes)`. Such strings are now emitted **1:1**
  (latin1) so bytes `>= 0x80` are not UTF-8-expanded (which corrupted the wire
  protocol). Genuine Unicode text (any code unit `> 0xFF`, e.g. `'中文'`) is
  UTF-8 encoded and length-prefixed by byte count, so it round-trips correctly
  instead of being truncated as before. ASCII output is unchanged. For full
  control over the bytes, pass a `Uint8List`.
- Add an extensive unit-test suite (encode/decode, nesting, round-trips,
  byte-string / binary safety, slicing, and error edge cases).
- Add GitHub Actions CI (`dart pub get` → `dart analyze --fatal-infos` →
  `dart test`) across an SDK matrix (`stable`, `3.0`).