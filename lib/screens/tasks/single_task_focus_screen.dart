import 'package:flutter/material.dart';
import '../../services/ai_service.dart';
import '../../services/supabase_service.dart';
import '../../widgets/custom_widgets.dart';

/// Distraction-free Single-Task Focus Mode (PulseSync Concept).
///
/// Displays one energy-matched task at a time with Soft Pastel styling,
/// gentle micro-interactions, and AI encouragement on completion.
class SingleTaskFocusScreen extends StatefulWidget {
  final List<Map<String, dynamic>> tasks;
  final EnergyLevel initialEnergy;
  final Future<bool?> Function(String taskId, String status)? onStatusUpdate;

  const SingleTaskFocusScreen({
    super.key,
    required this.tasks,
    this.initialEnergy = EnergyLevel.medium,
    this.onStatusUpdate,
  });

  @override
  State<SingleTaskFocusScreen> createState() => _SingleTaskFocusScreenState();
}

class _SingleTaskFocusScreenState extends State<SingleTaskFocusScreen> {
  final AIService _aiService = AIService();
  final GlobalKey<ConfettiBurstOverlayState> _confettiKey =
      GlobalKey<ConfettiBurstOverlayState>();

  late EnergyLevel _selectedEnergy;
  late List<Map<String, dynamic>> _matchedTasks;
  int _currentIndex = 0;
  bool _isUpdating = false;
  bool _isMatching = false;
  bool _hasUpdates = false;
  bool _usePastelTheme = true;
  String? _encouragementQuote;

  @override
  void initState() {
    super.initState();
    _selectedEnergy = widget.initialEnergy;
    _matchedTasks = _aiService.rankTasksByEnergyHeuristic(
      widget.tasks,
      _selectedEnergy,
    );
    _refineWithGemini();
  }

  Future<void> _refineWithGemini() async {
    if (_matchedTasks.isEmpty) return;
    setState(() => _isMatching = true);
    final refined = await _aiService.matchTasksByEnergy(
      _matchedTasks,
      _selectedEnergy,
    );
    if (!mounted) return;
    setState(() {
      _matchedTasks = refined;
      _currentIndex = 0;
      _isMatching = false;
    });
  }

  void _onEnergyChanged(EnergyLevel? energy) {
    if (energy == null || energy == _selectedEnergy) return;
    setState(() {
      _selectedEnergy = energy;
      _currentIndex = 0;
      _encouragementQuote = null;
      _matchedTasks = _aiService.rankTasksByEnergyHeuristic(
        widget.tasks.where((t) => !_isCompletedLocally(t)).toList(),
        _selectedEnergy,
      );
    });
    _refineWithGemini();
  }

  bool _isCompletedLocally(Map<String, dynamic> task) {
    final id = task['id']?.toString();
    if (id == null) return task['status'] == 'completed';
    final match = _matchedTasks.where((t) => t['id']?.toString() == id);
    if (match.isNotEmpty) {
      return match.first['status'] == 'completed';
    }
    return task['status'] == 'completed';
  }

  Future<bool?> _updateStatus(String taskId, String status) async {
    if (widget.onStatusUpdate != null) {
      return widget.onStatusUpdate!(taskId, status);
    }
    final res = await SupabaseService().updateTaskStatus(
      taskId: taskId,
      status: status,
    );
    return res['success'] == true;
  }

  Future<void> _completeCurrentTask() async {
    if (_matchedTasks.isEmpty || _isUpdating) return;
    final currentTask = _matchedTasks[_currentIndex];
    final taskId = currentTask['id']?.toString() ?? '';
    final taskTitle = currentTask['title']?.toString() ?? 'Task';

    setState(() => _isUpdating = true);
    try {
      final result = await _updateStatus(taskId, 'completed');
      if (result == false) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not update task status. Please try again.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      _hasUpdates = true;
      _confettiKey.currentState?.trigger();

      final quote = await _aiService.generateFocusEncouragement(
        taskTitle,
        _selectedEnergy,
      );

      if (!mounted) return;
      setState(() {
        _encouragementQuote = quote;
        _matchedTasks.removeAt(_currentIndex);
        if (_currentIndex >= _matchedTasks.length && _matchedTasks.isNotEmpty) {
          _currentIndex = 0;
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error completing task: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUpdating = false);
      }
    }
  }

  Future<void> _startCurrentTask() async {
    if (_matchedTasks.isEmpty || _isUpdating) return;
    final currentTask = _matchedTasks[_currentIndex];
    final taskId = currentTask['id']?.toString() ?? '';

    setState(() => _isUpdating = true);
    try {
      await _updateStatus(taskId, 'in_progress');
      _hasUpdates = true;
      if (!mounted) return;
      setState(() {
        _matchedTasks[_currentIndex]['status'] = 'in_progress';
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error updating task: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUpdating = false);
      }
    }
  }

  void _skipToNextTask() {
    if (_matchedTasks.length <= 1) return;
    setState(() {
      _encouragementQuote = null;
      _currentIndex = (_currentIndex + 1) % _matchedTasks.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final accent = PastelDesignTokens.accentForEnergy(_selectedEnergy);
    final gradientColors = PastelDesignTokens.gradientForEnergy(
      _selectedEnergy,
      isDark: isDark,
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.pop(context, _hasUpdates);
        }
      },
      child: ConfettiBurstOverlay(
        key: _confettiKey,
        child: Scaffold(
          body: AnimatedContainer(
            duration: const Duration(milliseconds: 350),
            decoration: BoxDecoration(
              gradient: _usePastelTheme
                  ? LinearGradient(
                      colors: gradientColors,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              color: _usePastelTheme ? null : colorScheme.surface,
            ),
            child: SafeArea(
              child: Column(
                children: [
                  _buildTopBar(colorScheme, accent),
                  const SizedBox(height: 8),
                  EnergySelectorBar(
                    selectedEnergy: _selectedEnergy,
                    onEnergyChanged: _onEnergyChanged,
                    usePastelStyle: _usePastelTheme,
                  ),
                  if (_encouragementQuote != null) ...[
                    const SizedBox(height: 12),
                    _buildEncouragementBanner(colorScheme, accent),
                  ],
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: _matchedTasks.isEmpty
                          ? _buildEmptyFocusState(colorScheme, accent)
                          : _buildSingleTaskCard(
                              _matchedTasks[_currentIndex],
                              colorScheme,
                              accent,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(ColorScheme colorScheme, Color accent) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context, _hasUpdates),
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Exit Focus Mode',
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PulseSync Focus',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                ),
                Text(
                  _isMatching
                      ? 'Matching tasks to your bandwidth...'
                      : _selectedEnergy.subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => setState(() => _usePastelTheme = !_usePastelTheme),
            icon: Icon(
              _usePastelTheme ? Icons.palette_rounded : Icons.palette_outlined,
              color: accent,
            ),
            tooltip: 'Toggle Soft Pastel Theme',
          ),
        ],
      ),
    );
  }

  Widget _buildEncouragementBanner(ColorScheme colorScheme, Color accent) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(PastelDesignTokens.cardRadius),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.auto_awesome_rounded, color: accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _encouragementQuote!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSingleTaskCard(
    Map<String, dynamic> task,
    ColorScheme colorScheme,
    Color accent,
  ) {
    final title = task['title']?.toString() ?? 'Untitled Task';
    final description =
        (task['description']?.toString() ?? '').trim().isNotEmpty
            ? task['description'].toString()
            : 'Take one calm, focused step forward.';
    final status = task['status']?.toString() ?? 'todo';
    final cognitiveLoad =
        task['cognitive_load']?.toString() ?? _selectedEnergy.cognitiveLoadKey;

    String dueDateLabel = 'Flexible due date';
    if (task['due_date'] != null) {
      final parsed = DateTime.tryParse(task['due_date'].toString());
      if (parsed != null) {
        dueDateLabel = 'Due ${parsed.day}/${parsed.month}/${parsed.year}';
      }
    }

    return Center(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: colorScheme.surface.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(PastelDesignTokens.cardRadius),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.14),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius:
                        BorderRadius.circular(PastelDesignTokens.pillRadius),
                  ),
                  child: Text(
                    'Task ${_currentIndex + 1} of ${_matchedTasks.length}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius:
                        BorderRadius.circular(PastelDesignTokens.pillRadius),
                  ),
                  child: Text(
                    '${cognitiveLoad.toUpperCase()} LOAD',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              title,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                height: 1.25,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              description,
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: colorScheme.onSurfaceVariant,
              ),
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Icon(Icons.calendar_today_rounded,
                    size: 15, color: colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(
                  dueDateLabel,
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  status == 'in_progress' ? 'In Progress' : 'To Do',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                onPressed: _isUpdating ? null : _completeCurrentTask,
                icon: _isUpdating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline_rounded),
                label: const Text(
                  'Complete Task',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.circular(PastelDesignTokens.pillRadius),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (status != 'in_progress')
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isUpdating ? null : _startCurrentTask,
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Start'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                              PastelDesignTokens.pillRadius),
                        ),
                      ),
                    ),
                  ),
                if (status != 'in_progress') const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _matchedTasks.length > 1 && !_isUpdating
                        ? _skipToNextTask
                        : null,
                    icon: const Icon(Icons.skip_next_rounded, size: 18),
                    label: const Text('Next Task'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                            PastelDesignTokens.pillRadius),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyFocusState(ColorScheme colorScheme, Color accent) {
    return Center(
      child: Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: colorScheme.surface.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(PastelDesignTokens.cardRadius),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.spa_rounded, size: 64, color: accent),
            const SizedBox(height: 16),
            Text(
              'All Caught Up!',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'No pending tasks match right now. Enjoy a calm moment.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context, _hasUpdates),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                shape: RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.circular(PastelDesignTokens.pillRadius),
                ),
              ),
              child: const Text('Back to Tasks'),
            ),
          ],
        ),
      ),
    );
  }
}
