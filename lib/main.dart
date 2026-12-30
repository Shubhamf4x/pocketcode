import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'theme/app_theme.dart';

void main() {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();

    FlutterError.onError = (details) {
      if (kDebugMode) FlutterError.presentError(details);
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      debugPrint('Unhandled platform error');
      return true;
    };

    ErrorWidget.builder = (details) => const _SafeErrorWidget();

    runApp(const PocketCodeApp());
  }, (error, stack) {
    debugPrint('Unhandled zone error');
  });
}

class _SafeErrorWidget extends StatelessWidget {
  const _SafeErrorWidget();

  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: AppColors.background,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              'Something went wrong rendering this view.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, fontSize: 14, decoration: TextDecoration.none),
            ),
          ),
        ),
      );
}
