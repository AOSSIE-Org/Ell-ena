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

/// Splits a meeting into one segment per occupied local calendar date.
///
/// Segment ends are exclusive; midnight belongs to the next date.
List<MeetingCalendarSegment> meetingCalendarSegments(
  DateTime start,
  int durationMinutes,
) {
  var segmentStart = start.toLocal();
  final end = segmentStart.add(Duration(minutes: durationMinutes));
  var day = DateTime(segmentStart.year, segmentStart.month, segmentStart.day);
  final segments = <MeetingCalendarSegment>[];
  while (segmentStart.isBefore(end)) {
    final nextDay = DateTime(day.year, day.month, day.day + 1);
    segments.add(MeetingCalendarSegment(
      day: day,
      start: segmentStart,
      end: end.isBefore(nextDay) ? end : nextDay,
      continued: segments.isNotEmpty,
    ));
    day = nextDay;
    segmentStart = nextDay;
  }
  return segments;
}
