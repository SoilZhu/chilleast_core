---
name: upstream-fix
description: Standard operating procedure for fixing upstream campus system HTML/API changes in chilleast_core while preserving sanitization, contracts, and downstream parity.
---

# Upstream Fix Workflow (`chilleast_core`)

Use this skill when an `UpstreamChangedException`, schema validation failure, or `agent-fix-upstream` issue reports that a campus subsystem (CAS, academic portal, library, electricity, sunshine, repairs, etc.) changed its HTML or JSON response format.

## 1. Sanitize First (Hard Red Line)
- Never place real student IDs, names, passwords, private keys, `TGC=TGT-` session cookies, `JSESSIONID` values, or long `Bearer` tokens into `test/` or `test/fixtures/`.
- Replace personal identifiers with deterministic placeholders (e.g., `2020000001`, `TEST_USER`, `REDACTED_TOKEN`).

## 2. Inspect & Update Contracts + Fixtures
1. Compare the sanitized new upstream sample against existing fixtures in `test/fixtures/` and contract docs in `docs/contracts/`.
2. Update the parser/gateway implementation in `lib/src/` (keep `chilleast_core` 100% pure Dart and Web conditional-export compatible).
3. Update the corresponding input fixture and expected output fixture in `test/fixtures/` (regenerate expected outputs via `dart test test/emit_expected_test.dart` if applicable, and verify `test/golden_test.dart`).
4. Update `docs/contracts/<domain>.md` if any field or error code changed.

## 3. Mandatory Verification
Run all of the following before opening the PR:
```bash
dart analyze --fatal-infos
dart test
grep -rnE -e "-----BEGIN .*PRIVATE KEY-----|TGC=TGT-|Bearer [A-Za-z0-9._-]{20,}|JSESSIONID=[A-Za-z0-9._-]{16,}" test/
```

## 4. Downstream Alignment Note
In the PR description, explicitly state whether the fix is:
- **Parser-internal** (no model/contract change needed in `chilleast-server`, `chilleast-cli`, or `ChillEast`), or
- **Contract-changing** (requires downstream alignment on next release tag).
