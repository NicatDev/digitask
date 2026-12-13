import 'package:mobile/core/server_time.dart';

class NotificationModel {
  final int id;
  final String title;
  final String message;
  final String notificationType;
  final DateTime createdAt;
  final bool isRead;
  final int? relatedTaskId;

  NotificationModel({
    required this.id,
    required this.title,
    required this.message,
    required this.notificationType,
    required this.createdAt,
    this.isRead = false,
    this.relatedTaskId,
  });

  static int? parseTaskId(Object? value) {
    final id = int.tryParse(value?.toString() ?? '');
    return id != null && id > 0 ? id : null;
  }

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    return NotificationModel(
      id: json['id'],
      title: json['title'],
      message: json['message'] ?? '',
      notificationType: json['notification_type'] ?? 'general',
      createdAt: parseServerTime(json['created_at']),
      isRead: json['is_read'] ?? false,
      relatedTaskId: parseTaskId(json['related_task']),
    );
  }
}
