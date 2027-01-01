import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ell_ena/services/ai_service.dart';
import 'package:ell_ena/widgets/custom_widgets.dart';
import 'package:ell_ena/screens/tasks/single_task_focus_screen.dart';

void main() {
  group('AIService Energy Matching', () {
    final aiService = AIService();
    final sampleTasks = [
      {
        'id': '1',
        'title': 'Reply to client email',
        'description': 'Quick check and reply.',
        'status': 'todo',
      },
      {
        'id': '2',
        'title': 'Architect database migration and security refactor',
        'description':
            'Design the full schema migration, review security boundaries, and implement rollback scripts across services.',
        'status': 'todo',
      },
      {
        'id': '3',
        'title': 'Already finished task',
        'description': 'Done',
        'status': 'completed',
      },
    ];

    test('excludes completed tasks and ranks calm tasks first for calm energy',
        () {
      final ranked = aiService.rankTasksByEnergyHeuristic(
        sampleTasks,
        EnergyLevel.calm,
      );

      expect(ranked.length, 2);
      expect(ranked.any((t) => t['id'] == '3'), isFalse);
      expect(ranked.first['id'], '1');
      expect(ranked.first['cognitive_load'], 'calm');
    });

    test('ranks high cognitive load tasks first for high energy', () {
      final ranked = aiService.rankTasksByEnergyHeuristic(
        sampleTasks,
        EnergyLevel.high,
      );

      expect(ranked.length, 2);
      expect(ranked.first['id'], '2');
      expect(ranked.first['cognitive_load'], 'high');
    });
  });

  group('EnergySelectorBar & SingleTaskFocusScreen', () {
    testWidgets('EnergySelectorBar triggers energy selection and focus button',
        (tester) async {
      EnergyLevel? selected;
      bool focusTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EnergySelectorBar(
              selectedEnergy: selected,
              onEnergyChanged: (e) => selected = e,
              onFocusModePressed: () => focusTapped = true,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Calm'));
      expect(selected, EnergyLevel.calm);

      await tester.tap(find.text('Focus'));
      expect(focusTapped, isTrue);
    });

    testWidgets(
        'SingleTaskFocusScreen shows one task, supports Next and Complete',
        (tester) async {
      final updatedStatuses = <String, String>{};
      final tasks = [
        {
          'id': 't1',
          'title': 'Check inbox notes',
          'description': 'Quickly review notes',
          'status': 'todo',
        },
        {
          'id': 't2',
          'title': 'Update team schedule',
          'description': 'Confirm times',
          'status': 'todo',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: SingleTaskFocusScreen(
            tasks: tasks,
            initialEnergy: EnergyLevel.calm,
            onStatusUpdate: (id, status) async {
              updatedStatuses[id] = status;
              return true;
            },
          ),
        ),
      );

      expect(find.text('PulseSync Focus'), findsOneWidget);
      expect(find.text('Task 1 of 2'), findsOneWidget);
      expect(find.text('Check inbox notes'), findsOneWidget);
      expect(find.text('Update team schedule'), findsNothing);

      await tester.tap(find.text('Next Task'));
      await tester.pump();
      expect(find.text('Task 2 of 2'), findsOneWidget);
      expect(find.text('Update team schedule'), findsOneWidget);

      await tester.tap(find.text('Complete Task'));
      await tester.pumpAndSettle();

      expect(updatedStatuses['t2'], 'completed');
      expect(find.text('Task 1 of 1'), findsOneWidget);

      // Switching energy after completion must not bring back the completed task.
      await tester.tap(find.text('High'));
      await tester.pumpAndSettle();
      expect(find.text('Task 1 of 1'), findsOneWidget);
      expect(find.text('Update team schedule'), findsNothing);
    });

    testWidgets(
        'SingleTaskFocusScreen preserves Start status on energy change and handles Start failure',
        (tester) async {
      bool shouldSucceed = false;
      final tasks = [
        {
          'id': 't1',
          'title': 'Check inbox notes',
          'description': 'Quickly review notes',
          'status': 'todo',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: SingleTaskFocusScreen(
            tasks: tasks,
            initialEnergy: EnergyLevel.calm,
            onStatusUpdate: (id, status) async => shouldSucceed,
          ),
        ),
      );

      // Failed Start should keep Start button visible and show error.
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.text('Start'), findsOneWidget);

      // Successful Start should update to In Progress and persist across energy change.
      shouldSucceed = true;
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.text('In Progress'), findsOneWidget);

      await tester.tap(find.text('High'));
      await tester.pumpAndSettle();
      expect(find.text('In Progress'), findsOneWidget);
    });
  });
}
