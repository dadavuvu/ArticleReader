import 'dart:convert';

import 'package:flutter/services.dart';

/// Decodes TXT bytes: UTF-8 first, then EUC-KR through the Android JDK
/// (Dart has no EUC-KR codec). See MainActivity.kt.
Future<String> decodeText(Uint8List bytes) async {
  const channel = MethodChannel('articlereader/charset');
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    final decoded = await channel.invokeMethod<String>('decode', {'bytes': bytes, 'charset': 'EUC-KR'});
    text = decoded ?? '';
  }
  return text.startsWith('﻿') ? text.substring(1) : text;
}
