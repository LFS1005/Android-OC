import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'feel/feel.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(Feel.load());
  runApp(const ProviderScope(child: OcPocketApp()));
}
