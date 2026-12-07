# Repository Guidelines for AI Agents

- **Pure Dart Boundary**: Keep `chilleast_core` 100% pure Dart (no `package:flutter` imports) and preserve Web (`dart.library.js_interop`) conditional export compatibility.
- **Fixture Sanitization**: Never commit real student IDs, passwords, private keys, or `TGC=TGT-` session cookies inside `test/fixtures/`.
- **Contract Alignment**: When changing domain models or gateway outputs, update `docs/contracts/` and `test/fixtures/` (`test/emit_expected_test.dart`, `test/golden_test.dart`) together so `chilleast-server` stays aligned.
- **Mandatory Checks**: Before finishing any change, always run `dart analyze --fatal-infos` and `dart test`.
