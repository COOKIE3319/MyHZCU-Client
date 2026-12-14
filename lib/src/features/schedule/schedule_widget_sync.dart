import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'schedule_models.dart';

/// Pushes current schedule items to the native Android Home Screen AppWidget
/// (`ScheduleWidgetProvider`) via a lightweight platform channel.
final class ScheduleWidgetSync {
  ScheduleWidgetSync._();

  static const _channel = MethodChannel('app.myhzcu.my_hzcu/schedule_widget');

  static Future<void> sync(List<ScheduleItem> allItems) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    if (WidgetsBinding.instance is! WidgetsFlutterBinding) {
      return;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final relevant =
        allItems
            .where((item) => item.isSameDay(today) || item.isSameDay(tomorrow))
            .toList()
          ..sort((a, b) {
            final d = a.date.compareTo(b.date);
            if (d != 0) {
              return d;
            }
            return a.startMinute.compareTo(b.startMinute);
          });

    final payload = jsonEncode(
      relevant
          .map(
            (item) => {
              'date': formatIsoDate(item.date),
              'title': item.title,
              'time': item.timeRangeLabel,
              'location': item.location.isEmpty ? '待定地点' : item.location,
              'watermark': item.watermarkChar,
              'startMinute': item.startMinute,
              'effectiveEndMinute': item.effectiveEndMinute,
            },
          )
          .toList(),
    );

    try {
      await _channel.invokeMethod<void>('updateScheduleWidget', {
        'itemsJson': payload,
      });
    } on MissingPluginException {
      // Ignored in tests or platforms without the widget receiver.
    } catch (_) {
      // Non-fatal: widget update should never interrupt app schedule actions.
    }
  }
}
