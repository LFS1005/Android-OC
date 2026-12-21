import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oc_pocket/api/models.dart';
import 'package:oc_pocket/theme/app_theme.dart';

void main() {
  test('OcSession parses v1 session json', () {
    final session = OcSession.fromRaw({
      'id': 'ses_abc',
      'title': 'Fix build',
      'directory': '/root',
      'time': {'created': 1000, 'updated': 2000},
    });
    expect(session.id, 'ses_abc');
    expect(session.title, 'Fix build');
    expect(session.updated, 2000);
  });

  test('OcMessage extracts parts and model', () {
    final message = OcMessage.fromRaw({
      'info': {
        'id': 'msg_1',
        'role': 'assistant',
        'model': {'providerID': 'anthropic', 'modelID': 'claude'},
      },
      'parts': [
        {'id': 'prt_1', 'type': 'text', 'text': 'hello'},
      ],
    });
    expect(message.role, 'assistant');
    expect(message.modelID, 'claude');
    expect(message.parts.first['text'], 'hello');
  });

  test('theme builds', () {
    final theme = buildOcTheme();
    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, OcColors.bg);
  });
}
