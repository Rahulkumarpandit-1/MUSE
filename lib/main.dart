import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/bootstrap.dart';

Future<void> main() async {
  final audioEngine = await bootstrap();
  runApp(MuseApp(audioEngine: audioEngine));
}
