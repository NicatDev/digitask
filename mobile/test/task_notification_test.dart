import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/api_client.dart';
import 'package:mobile/core/services/notification_service.dart';
import 'package:mobile/screens/notifications/notifications_screen.dart';
import 'package:mobile/screens/tasks/widgets/task_card.dart';
import 'package:mobile/screens/tasks/widgets/task_detail_modal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final api = ApiClient();
  late Dio originalDio;

  setUp(() {
    originalDio = api.dio;
    api.dio = Dio();
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() {
    api.dio.close();
    api.dio = originalDio;
  });

  testWidgets('Only task-linked notifications save a destination', (
    tester,
  ) async {
    final service = NotificationService();
    final notifications = [
      {
        'id': 1,
        'title': 'Survey saved',
        'notification_type': 'survey_saved',
        'related_task': 42,
        'created_at': '2026-12-13T10:00:00Z',
      },
      {
        'id': 2,
        'title': 'Event created',
        'notification_type': 'event_created',
        'related_task': null,
        'created_at': '2026-12-13T10:00:00Z',
      },
    ];
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: notifications,
          ),
        ),
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: NotificationsScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Event created'));
    expect(service.pendingTaskId.value, isNull);

    await tester.tap(find.text('Survey saved'));
    await tester.pump();
    expect(service.pendingTaskId.value, 42);

    const storage = FlutterSecureStorage();
    const pendingKey = 'pending_notification_task_id';
    expect(await storage.read(key: pendingKey), '42');
    service.clearPendingTask(42);
    await tester.pump();
    expect(await storage.read(key: pendingKey), isNull);
  });

  testWidgets('Full-height task sheet keeps its title below the status bar', (
    tester,
  ) async {
    const statusBarHeight = 56.0;
    tester.view.padding = const FakeViewPadding(top: statusBarHeight);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetDevicePixelRatio);

    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.resolve(
          Response(requestOptions: options, statusCode: 200, data: []),
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskCard(
            task: const {'id': 42, 'title': 'Example task'},
            allServices: const [],
            allUsers: const [],
            onEdit: () {},
            onRefresh: () {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('#42 - Example task'));
    await tester.pumpAndSettle();

    final title = find.descendant(
      of: find.byType(TaskDetailModal),
      matching: find.text('Example task'),
    );
    expect(tester.getTopLeft(title).dy, greaterThanOrEqualTo(statusBarHeight));
  });
}
