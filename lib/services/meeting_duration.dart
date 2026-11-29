/// Default meeting length when a stored meeting has no usable duration.
const int defaultMeetingDurationMinutes = 60;

/// Returns a safe positive whole-minute duration for a stored meeting.
///
/// Supabase/JSON may decode numeric values as [int] or [double], so the raw
/// value is accepted as any finite [num]. Missing, non-numeric, non-finite,
/// zero and negative values fall back to [defaultMeetingDurationMinutes].
int meetingDurationMinutes(Map<String, dynamic> meeting) {
  final raw = meeting['duration_minutes'];
  if (raw is num && raw.isFinite && raw > 0) {
    final wholeMinutes = raw.toInt();
    if (wholeMinutes > 0) return wholeMinutes;
  }
  return defaultMeetingDurationMinutes;
}

/// A single calendar entry for one day occupied by a multi-day meeting.
class MeetingCalendarSegment {
  const MeetingCalendarSegment({
    required this.day,
    required this.start,
    required this.end,
    required this.continued,
  });

  final DateTime day;
  final DateTime start;
  final DateTime end;
  final bool continued;
}

/// Splits a meeting into local calendar segments inside the displayed range.
///
/// [firstDay] and [lastDay] are inclusive calendar dates; their time fields
/// and time zones are ignored. Segment ends are exclusive.
List<MeetingCalendarSegment> meetingCalendarSegments(
  DateTime start,
  int durationMinutes, {
  required DateTime firstDay,
  required DateTime lastDay,
}) {
  final localStart = start.toLocal();
  final rangeStart = DateTime(firstDay.year, firstDay.month, firstDay.day);
  final rangeEnd = DateTime(lastDay.year, lastDay.month, lastDay.day + 1);
  if (durationMinutes <= 0 ||
      !rangeStart.isBefore(rangeEnd) ||
      !localStart.isBefore(rangeEnd)) {
    return [];
  }

  // Clamp before adding the duration so out-of-range meetings never expand
  // beyond the dates the calendar can display.
  final minutesToRangeEnd = rangeEnd.difference(localStart).inMinutes;
  final end = durationMinutes > minutesToRangeEnd
      ? rangeEnd
      : localStart.add(Duration(minutes: durationMinutes));
  var segmentStart = localStart.isBefore(rangeStart) ? rangeStart : localStart;
  var day = DateTime(segmentStart.year, segmentStart.month, segmentStart.day);
  final segments = <MeetingCalendarSegment>[];
  while (segmentStart.isBefore(end)) {
    final nextDay = DateTime(day.year, day.month, day.day + 1);
    segments.add(MeetingCalendarSegment(
      day: day,
      start: segmentStart,
      end: end.isBefore(nextDay) ? end : nextDay,
      continued: segmentStart.isAfter(localStart),
    ));
    day = nextDay;
    segmentStart = nextDay;
  }
  return segments;
}
