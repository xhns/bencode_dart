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
- Fix string encoding bug: non-ASCII (UTF-8) strings were corrupted on encode
  because the length prefix counted UTF-16 code units while bytes were
  truncated. Strings are now encoded as UTF-8 and length-prefixed by byte count,
  so values like `'中文'` round-trip correctly. ASCII output is unchanged.
- Add an extensive unit-test suite (encode/decode, nesting, round-trips,
  byte-string / binary safety, slicing, and error edge cases).
- Add GitHub Actions CI (`dart pub get` → `dart analyze --fatal-infos` →
  `dart test`) across an SDK matrix (`stable`, `3.0`).