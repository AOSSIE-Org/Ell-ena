import 'dart:convert';

import 'package:ell_ena/screens/calendar/calendar_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('meetings appear in each hour they occupy', (tester) async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day, 14);
    SharedPreferences.setMockInitialValues({
      'calendar_last_fetch_time': now.toIso8601String(),
      'calendar_meetings': jsonEncode([
        {
          'id': 'standup',
          'title': 'Team standup',
          'meeting_date': start.toIso8601String(),
          'duration_minutes': 75,
        },
        {
          'id': 'planning',
          'title': 'Planning',
          'meeting_date': start.toIso8601String(),
          'duration_minutes': 60,
        },
      ]),
    });
    await tester.binding.setSurfaceSize(const Size(800, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(home: CalendarScreen()));
    await tester.pumpAndSettle();

    Finder eventInHour(String hour, String title) => find.descendant(
          of: find.ancestor(of: find.text(hour), matching: find.byType(Row)),
          matching: find.text(title),
        );

    expect(eventInHour('2:00 pm', 'Team standup'), findsOneWidget);
    expect(eventInHour('3:00 pm', 'Team standup'), findsOneWidget);
    expect(eventInHour('4:00 pm', 'Team standup'), findsNothing);
    expect(find.text('2:00 PM - 3:15 PM'), findsNWidgets(2));
    expect(eventInHour('2:00 pm', 'Planning'), findsOneWidget);
    expect(eventInHour('3:00 pm', 'Planning'), findsNothing);
  });
}
