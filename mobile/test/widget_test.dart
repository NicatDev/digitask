import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/api_client.dart';
import 'package:mobile/core/services/notification_service.dart';
import 'package:mobile/main.dart';
import 'package:mobile/screens/tasks/widgets/task_detail_modal.dart';

void main() {
  testWidgets('A task notification waits for a successful login', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final service = NotificationService();
    final api = ApiClient();
    final originalDio = api.dio;
    final requests = <String>[];
    api.dio = Dio();
    addTearDown(() {
      api.dio.close();
      api.dio = originalDio;
    });

    AndroidFlutterLocalNotificationsPlugin.registerWith();
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options.path);
          // Keep background FCM and WebSocket startup outside this widget test.
          if (options.path == '/notifications/unread_count/') return;

          final Object? data = switch (options.path) {
            '/token/' => {'access': 'test-access', 'refresh': 'test-refresh'},
            '/tasks/tasks/42/' => {'id': 42, 'title': 'Notification task'},
            _ => <dynamic>[],
          };
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode:
                  options.path == '/users/me/' ||
                      options.path == '/dashboard/stats/'
                  ? 204
                  : 200,
              data: data,
            ),
          );
        },
      ),
    );

    service.openTaskFromNotification(42);
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('Daxil ol'), findsOneWidget);
    expect(requests, isNot(contains('/tasks/tasks/42/')));
    expect(service.pendingTaskId.value, 42);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'test-user');
    await tester.enterText(fields.at(1), 'test-password');
    await tester.tap(find.text('Daxil ol'));
    await tester.pumpAndSettle();

    expect(requests.where((path) => path == '/tasks/tasks/42/'), hasLength(1));
    expect(find.byType(TaskDetailModal), findsOneWidget);
    expect(find.text('Notification task'), findsOneWidget);
    expect(service.pendingTaskId.value, isNull);
  });
}
