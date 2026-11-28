import 'package:flutter_test/flutter_test.dart';
import 'package:ell_ena/services/supabase_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SupabaseService Team Switching and Membership Tests', () {
    late SupabaseService service;

    setUp(() {
      service = SupabaseService();
    });

    test('generateTeamId generates valid 6-character alphanumeric code', () {
      final code1 = service.generateTeamId();
      final code2 = service.generateTeamId();

      expect(code1.length, equals(6));
      expect(code2.length, equals(6));
      expect(RegExp(r'^[A-Z0-9]{6}$').hasMatch(code1), isTrue);
      expect(RegExp(r'^[A-Z0-9]{6}$').hasMatch(code2), isTrue);
      expect(code1, isNot(equals(code2)));
    });

    test('switchTeam returns error when not initialized', () async {
      // Service is not initialized in raw unit test environment
      final result = await service.switchTeam('test-team-uuid');

      expect(result['success'], isFalse);
      expect(result['error'], contains('Supabase is not initialized'));
    });

    test('getUserTeams returns error when not initialized', () async {
      final result = await service.getUserTeams('test@example.com');

      expect(result['success'], isFalse);
      expect(result['error'], contains('Supabase is not initialized'));
      expect(result['teams'], isEmpty);
    });

    test('getUserNameById returns fallback string when member not in cache', () {
      final name = service.getUserNameById('non-existent-user-id');
      expect(name, equals('Team Member'));
    });
  });
}
