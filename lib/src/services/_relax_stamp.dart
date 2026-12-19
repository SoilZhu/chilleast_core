import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Computes the `X-SR-A` request signature header used by Relax/CMDB JSON-RPC
/// backends (`bxpt.hunau.edu.cn` and `ehall.hunau.edu.cn`).
String computeRelaxStamp(dynamic payload, int timestamp) {
  final rawStamp = 'jsonrpc: ${jsonEncode(payload)}';
  final hash = md5.convert(utf8.encode(rawStamp)).toString();
  return hash + timestamp.toRadixString(16);
}
