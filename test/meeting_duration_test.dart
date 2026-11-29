import 'package:flutter_test/flutter_test.dart';

import 'package:ell_ena/services/meeting_duration.dart';

void main() {
  group('meetingDurationMinutes', () {
    test('uses the stored whole-minute duration', () {
      expect(meetingDurationMinutes({'duration_minutes': 90}), 90);
    });

    test('accepts a JSON-decoded double', () {
      expect(meetingDurationMinutes({'duration_minutes': 90.0}), 90);
    });

    test('uses the default for missing or invalid values', () {
      expect(meetingDurationMinutes({}), defaultMeetingDurationMinutes);
      expect(
        meetingDurationMinutes({'duration_minutes': '90'}),
        defaultMeetingDurationMinutes,
      );
      expect(
        meetingDurationMinutes({'duration_minutes': 0}),
        defaultMeetingDurationMinutes,
      );
      expect(
        meetingDurationMinutes({'duration_minutes': -30}),
        defaultMeetingDurationMinutes,
      );
      expect(
        meetingDurationMinutes({'duration_minutes': double.nan}),
        defaultMeetingDurationMinutes,
      );
    });

    test('falls back when a fractional duration truncates to zero', () {
      expect(
        meetingDurationMinutes({'duration_minutes': 0.5}),
        defaultMeetingDurationMinutes,
      );
    });
  });

  group('meetingCalendarSegments', () {
    List<MeetingCalendarSegment> segmentsFor(DateTime start, int duration) {
      return meetingCalendarSegments(
        start,
        duration,
        firstDay: DateTime.utc(2026, 1, 1),
        lastDay: DateTime.utc(2026, 3, 31),
      );
    }

    test('does not create a continuation when a meeting ends at midnight', () {
      final segments = segmentsFor(
        DateTime(2026, 1, 10, 23, 0),
        60,
      );

      expect(segments, hasLength(1));
      expect(segments.single.day, DateTime(2026, 1, 10));
      expect(segments.single.end, DateTime(2026, 1, 11));
      expect(segments.single.continued, isFalse);
    });

    test('converts a stored UTC timestamp to local time before splitting', () {
      final localStart = DateTime(2026, 1, 10, 23);
      final segments = segmentsFor(localStart.toUtc(), 120);

      expect(segments.map((segment) => segment.day), [
        DateTime(2026, 1, 10),
        DateTime(2026, 1, 11),
      ]);
      expect(segments.first.start, localStart);
      expect(segments.last.end, DateTime(2026, 1, 11, 1));
    });

    test('includes meetings in the final minute of a spring-forward date', () {
      final start = DateTime(2026, 3, 8, 23, 59);
      final segments = segmentsFor(start, 1);

      expect(segments, hasLength(1));
      expect(segments.single.day, DateTime(2026, 3, 8));
      expect(segments.single.start, start);
      expect(segments.single.end, DateTime(2026, 3, 9));
    });

    test('creates one segment for every occupied date', () {
      final segments = segmentsFor(
        DateTime(2026, 1, 10, 10, 0),
        2880,
      );

      expect(segments.map((s) => s.day), [
        DateTime(2026, 1, 10),
        DateTime(2026, 1, 11),
        DateTime(2026, 1, 12),
      ]);
      expect(segments.first.start, DateTime(2026, 1, 10, 10, 0));
      expect(segments[1].start, DateTime(2026, 1, 11));
      expect(segments.last.end, DateTime(2026, 1, 12, 10, 0));
      expect(segments.skip(1).every((s) => s.continued), isTrue);
    });

    test('clips an ongoing meeting to the dates the calendar can show', () {
      final segments = meetingCalendarSegments(
        DateTime(2026, 1, 10, 10),
        4 * 24 * 60,
        firstDay: DateTime.utc(2026, 1, 11),
        lastDay: DateTime.utc(2026, 1, 12),
      );

      expect(segments.map((segment) => segment.day), [
        DateTime(2026, 1, 11),
        DateTime(2026, 1, 12),
      ]);
      expect(segments.first.start, DateTime(2026, 1, 11));
      expect(segments.first.continued, isTrue);
      expect(segments.last.end, DateTime(2026, 1, 13));
    });
  });
}
