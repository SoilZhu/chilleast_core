/// A minimal JSON Schema (2020-12) validator for the fixture contract tests.
///
/// Why not `json_schema` from pub? The schemas in `test/fixtures/**/schema*.json`
/// are emitted by `scripts/derive_schema.py` and deliberately use only a small
/// subset of the spec:
///
///   type / properties / required / additionalProperties / items
///
/// Validating that subset takes ~80 lines, keeps the dependency list clean, and
/// makes failures read in our own vocabulary ("course.dayOfWeek should be
/// integer, saw string"). The TypeScript side uses real ajv against the same
/// files, so full-spec conformance is still exercised there.
///
/// Unsupported keywords are ignored rather than rejected, which is the right
/// trade-off for a one-way draft: if the Python deriver gains a keyword, this
/// validator keeps working (just without checking that keyword) instead of
/// failing the whole suite.
library;

import 'dart:convert';

/// Thrown when a document does not satisfy a schema.
class SchemaViolation implements Exception {
  SchemaViolation(this.path, this.message);

  /// Dotted path to the offending node, e.g. `courses[2].dayOfWeek`.
  final String path;
  final String message;

  @override
  String toString() => 'SchemaViolation at $path: $message';
}

/// Validates [document] against [schema]. Throws [SchemaViolation] on the first
/// mismatch found.
void validateAgainstSchema(
  Object? document,
  Map<String, dynamic> schema, {
  String path = r'$',
}) {
  final typeSpec = schema['type'];
  if (typeSpec != null) {
    final allowed = typeSpec is List
        ? typeSpec.map((t) => t.toString()).toList()
        : <String>[typeSpec.toString()];
    if (!allowed.any((t) => _matchesType(document, t))) {
      throw SchemaViolation(
        path,
        'expected ${allowed.join(' | ')}, saw ${_describe(document)}',
      );
    }
  }

  // Objects.
  if (document is Map) {
    final properties = schema['properties'];
    if (properties is Map) {
      final required = schema['required'];
      if (required is List) {
        for (final key in required) {
          if (!document.containsKey(key)) {
            throw SchemaViolation(path, 'missing required property "$key"');
          }
        }
      }
      for (final entry in properties.entries) {
        final key = entry.key.toString();
        if (!document.containsKey(key)) continue;
        validateAgainstSchema(
          document[key],
          (entry.value as Map).cast<String, dynamic>(),
          path: '$path.$key',
        );
      }
      if (schema['additionalProperties'] == false) {
        final known = properties.keys.map((k) => k.toString()).toSet();
        for (final key in document.keys) {
          if (!known.contains(key.toString())) {
            throw SchemaViolation(
              path,
              'unexpected property "$key" '
              '(schema does not declare it; relax the deriver or the sample)',
            );
          }
        }
      }
    }
  }

  // Arrays.
  if (document is List) {
    final items = schema['items'];
    if (items is Map) {
      for (var i = 0; i < document.length; i++) {
        validateAgainstSchema(
          document[i],
          items.cast<String, dynamic>(),
          path: '$path[$i]',
        );
      }
    }
  }
}

bool _matchesType(Object? value, String type) {
  switch (type) {
    case 'null':
      return value == null;
    case 'boolean':
      return value is bool;
    case 'integer':
      return value is int;
    case 'number':
      return value is num;
    case 'string':
      return value is String;
    case 'array':
      return value is List;
    case 'object':
      return value is Map;
    default:
      // Unknown type keyword: don't block the suite over it.
      return true;
  }
}

String _describe(Object? value) {
  if (value == null) return 'null';
  if (value is String) return 'string';
  if (value is bool) return 'boolean';
  if (value is int) return 'integer';
  if (value is double) return 'number';
  if (value is List) return 'array';
  if (value is Map) return 'object';
  return value.runtimeType.toString();
}

/// Convenience: parse [schemaJson] and validate [document], returning nothing on
/// success so call sites read as a plain assertion.
void expectValidAgainst(String schemaJson, Object? document) {
  final schema = jsonDecode(schemaJson);
  if (schema is! Map) {
    throw SchemaViolation(r'$', 'schema root must be an object');
  }
  validateAgainstSchema(document, schema.cast<String, dynamic>());
}
