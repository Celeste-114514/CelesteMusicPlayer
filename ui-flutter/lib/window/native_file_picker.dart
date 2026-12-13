import 'package:flutter/services.dart';

/// Windows dialogs owned by the Flutter runner window.
abstract final class NativeFilePicker {
  static const _channel = MethodChannel('celeste/window');
  static const images = ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'];
  static const audio = [
    'flac',
    'wav',
    'mp3',
    'm4a',
    'aac',
    'ogg',
    'opus',
    'ape',
    'wv',
    'dsf',
    'dff',
    'wma',
    'tta',
    'mpc',
    'tak',
    'mp2',
    'amr',
    'au',
    'mod',
    's3m',
    'xm'
  ];

  static Future<List<String>> _pick(
    String mode,
    String title, {
    List<String> extensions = const [],
    String? suggestedName,
    bool multiple = false,
  }) async =>
      await _channel.invokeListMethod<String>('pickPath', {
        'mode': mode,
        'title': title,
        'extensions': extensions,
        'suggestedName': suggestedName,
        'multiple': multiple,
      }) ??
      [];

  static Future<String?> folder(String title) async =>
      (await _pick('folder', title)).firstOrNull;

  static Future<String?> open(String title, List<String> extensions) async =>
      (await _pick('open', title, extensions: extensions)).firstOrNull;

  static Future<List<String>> openMultiple(
          String title, List<String> extensions) =>
      _pick('open', title, extensions: extensions, multiple: true);

  static Future<String?> save(
          String title, String extension, String suggestedName) async =>
      (await _pick('save', title,
              extensions: [extension], suggestedName: suggestedName))
          .firstOrNull;
}
