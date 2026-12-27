import 'dart:async';

import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/services/notification_service.dart';
import 'package:mobile/main.dart' as app;

class _FirebaseHost extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [];

  @override
  Future<CoreInitializeResponse> initializeApp(
    String appName,
    CoreFirebaseOptions options,
  ) async => CoreInitializeResponse(
    name: appName,
    options: options,
    pluginConstants: {},
  );
}

void main() {
  for (final fromTap in [false, true]) {
    final launch = fromTap ? 'a task notification' : 'the app icon';
    testWidgets('iOS launch from $launch does not wait for FCM', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      TestFirebaseCoreHostApi.setUp(_FirebaseHost());
      FlutterSecureStorage.setMockInitialValues({});
      final initialMessage = Completer<Map<String, dynamic>?>();
      final calls = <String>[];
      const channel = MethodChannel('plugins.flutter.io/firebase_messaging');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'Messaging#getInitialMessage') {
          return initialMessage.future;
        }
        return null;
      });

      final flutterError = FlutterError.onError;
      final platformError = PlatformDispatcher.instance.onError;
      try {
        // Give runApp's warm-up frame this test's clock.
        await tester.pumpWidget(const SizedBox.shrink());
        await app.main();
        FlutterError.onError = flutterError;
        PlatformDispatcher.instance.onError = platformError;
        expect(calls, isEmpty);
        await tester.pumpAndSettle();
        expect(find.text('Daxil ol'), findsOneWidget);
        expect(calls, contains('Messaging#getInitialMessage'));
        expect(calls, isNot(contains('Messaging#requestPermission')));
        final service = NotificationService();
        expect(service.pendingTaskId.value, isNull);

        initialMessage.complete(
          fromTap
              ? {
                  'data': {'type': 'notification', 'task_id': '42'},
                }
              : null,
        );
        await tester.pump();
        expect(service.pendingTaskId.value, fromTap ? 42 : null);
        expect(find.text('Daxil ol'), findsOneWidget);
        if (fromTap) service.clearPendingTask(42);
        await tester.pump();
      } finally {
        FlutterError.onError = flutterError;
        PlatformDispatcher.instance.onError = platformError;
        debugDefaultTargetPlatformOverride = null;
        TestFirebaseCoreHostApi.setUp(null);
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
  }
}
