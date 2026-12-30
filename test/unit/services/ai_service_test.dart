import 'package:flutter_test/flutter_test.dart';
import 'package:ell_ena/services/ai_service.dart';

void main() {
  group('AIService.isMeetingRelatedQuery', () {
    late AIService aiService;

    setUp(() {
      aiService = AIService();
    });

    group('detects meeting-related queries', () {
      test('returns true for "last meeting" query', () {
        expect(
          aiService.isMeetingRelatedQuery('what did we discuss in the last meeting?'),
          isTrue,
        );
      });

      test('returns true for meeting transcript query', () {
        expect(
          aiService.isMeetingRelatedQuery('show me the meeting transcript'),
          isTrue,
        );
      });

      test('returns true for call-related query', () {
        expect(
          aiService.isMeetingRelatedQuery('what was mentioned in the call?'),
          isTrue,
        );
      });

      test('returns true for discussion query', () {
        expect(
          aiService.isMeetingRelatedQuery('send me the last discussion summary'),
          isTrue,
        );
      });

      test('returns true for meeting minutes query', () {
        expect(
          aiService.isMeetingRelatedQuery('where are the minutes from yesterday?'),
          isTrue,
        );
      });

      test('returns true for recording query', () {
        expect(
          aiService.isMeetingRelatedQuery('do we have a recording?'),
          isTrue,
        );
      });

      test('returns true with UPPERCASE query', () {
        expect(
          aiService.isMeetingRelatedQuery('WHAT WAS DISCUSSED IN THE MEETING?'),
          isTrue,
        );
      });

      test('returns true with MixedCase query', () {
        expect(
          aiService.isMeetingRelatedQuery('Show Me The Meeting Transcript'),
          isTrue,
        );
      });
    });

    group('rejects non-meeting queries', () {
      test('returns false for task creation query', () {
        expect(
          aiService.isMeetingRelatedQuery('create a task for tomorrow'),
          isFalse,
        );
      });

      test('returns false for ticket update query', () {
        expect(
          aiService.isMeetingRelatedQuery('update ticket status to resolved'),
          isFalse,
        );
      });

      test('returns false for general help query', () {
        expect(
          aiService.isMeetingRelatedQuery('how do I use this app?'),
          isFalse,
        );
      });

      test('returns false for standalone "discussed" without existing phrase', () {
        expect(
          aiService.isMeetingRelatedQuery('Please create a ticket for the bug we discussed'),
          isFalse,
        );
      });
    });

    group('edge cases', () {
      test('returns false for empty string', () {
        expect(
          aiService.isMeetingRelatedQuery(''),
          isFalse,
        );
      });

      test('returns false for whitespace only', () {
        expect(
          aiService.isMeetingRelatedQuery('   '),
          isFalse,
        );
      });

      test('returns true for query with extra whitespace', () {
        expect(
          aiService.isMeetingRelatedQuery('  what was in the   meeting  ?  '),
          isTrue,
        );
      });
    });

    group('preserves original behavior', () {
      test('detects "last discussed" (compound phrase)', () {
        expect(
          aiService.isMeetingRelatedQuery('what was last discussed?'),
          isTrue,
        );
      });

      test('detects "previous meeting" (compound phrase)', () {
        expect(
          aiService.isMeetingRelatedQuery('notes from previous meeting'),
          isTrue,
        );
      });

      test('detects "talked about" (compound phrase)', () {
        expect(
          aiService.isMeetingRelatedQuery('what did we talked about yesterday'),
          isTrue,
        );
      });
    });
  });
}
