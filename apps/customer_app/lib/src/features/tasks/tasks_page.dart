import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

/// «مهامي»: long jobs the server works on by itself (compare prices, a report,
/// fill a form on a site). The customer can close the app; a push arrives when
/// a task finishes or needs their yes before sending a form. Payments are never
/// made for them.
class TasksPage extends StatefulWidget {
  const TasksPage({super.key, required this.api, required this.onOpenChat});

  final ChatFlexApiClient api;
  final void Function(int conversationId) onOpenChat;

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  List<Map<String, dynamic>>? _tasks;
  int? _dailyLimit;
  bool _failed = false;
  bool _starting = false;
  Timer? _poll;
  final _goal = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _goal.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final body = await widget.api.agentTasks();
      if (!mounted) return;
      final tasks = (body['data'] as List).cast<Map<String, dynamic>>();
      setState(() {
        _tasks = tasks;
        _dailyLimit = (body['meta'] as Map?)?['daily_limit'] as int?;
        _failed = false;
      });
      // While something is working, the list follows it every few seconds.
      _poll?.cancel();
      if (tasks.any(
        (t) => t['status'] == 'queued' || t['status'] == 'running',
      )) {
        _poll = Timer(const Duration(seconds: 5), _load);
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _start() async {
    final goal = _goal.text.trim();
    if (goal.length < 4 || _starting) return;
    setState(() => _starting = true);
    try {
      await widget.api.startAgentTask(goal);
      _goal.clear();
      if (mounted) FocusScope.of(context).unfocus();
      await _load();
    } on DioException catch (e) {
      final code = (e.response?.data is Map) ? e.response!.data['code'] : null;
      _say(switch (code) {
        'daily_limit' => 'خلصت مهامك لليوم. تقدر تزيد بالاشتراك.',
        'too_many_open' => 'عندك 3 مهام شغالات، استنى وحدة تكمل.',
        'content_blocked' => 'ما نقدروش نساعدوا في هذا الطلب لأنه مخالف لقواعد المحتوى في ChatFlex.',
        _ => 'ما قدرناش نبدوا المهمة، جرّب بعد شوية.',
      });
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _answer(int id, bool approve) async {
    try {
      await widget.api.answerAgentTask(id, approve);
      await _load();
    } catch (_) {
      _say('ما وصلش ردك، جرّب مرة ثانية.');
    }
  }

  Future<void> _cancel(int id) async {
    try {
      await widget.api.cancelAgentTask(id);
      await _load();
    } catch (_) {
      _say('ما قدرناش نوقفها توا.');
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _tasks;
    return Scaffold(
      appBar: AppBar(title: const Text('مهامي')),
      body: RefreshIndicator(
        color: ChatFlexColors.orange,
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('tasks-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _newTask(context),
            const SizedBox(height: 16),
            if (tasks == null && !_failed)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (tasks == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'ما قدرناش نجيبوا المهام. اسحب لتحت باش تعاود.',
                  textAlign: TextAlign.center,
                ),
              )
            else if (tasks.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'ما عندكش مهام. اكتب فوق شن تبي، ولا قولها في الدردشة '
                  '(مثلا: «قارنلي سعر غسالة سامسونج في محلات طرابلس»).',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              )
            else
              for (final task in tasks)
                _TaskCard(
                  task: task,
                  onAnswer: (yes) => _answer(task['id'] as int, yes),
                  onCancel: () => _cancel(task['id'] as int),
                  onOpenChat: task['conversation_id'] is int
                      ? () {
                          Navigator.of(context).pop();
                          widget.onOpenChat(task['conversation_id'] as int);
                        }
                      : null,
                ),
          ],
        ),
      ),
    );
  }

  Widget _newTask(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '🛠️ مهمة تخدم وحدها',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'نفتح المواقع وندوّر ونقارن ونعبّي النماذج، وانت سكّر التطبيق. '
              'نبعتلك إشعار لما نكمل، ونسألك قبل أي حجز. الدفع ديما انت اللي تديره.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('task-goal'),
              controller: _goal,
              minLines: 2,
              maxLines: 5,
              maxLength: 1200,
              textInputAction: TextInputAction.newline,
              decoration: const InputDecoration(
                hintText: 'مثلا: جهزلي تقرير على أرخص تذاكر طرابلس–إسطنبول الشهر الجاي',
                counterText: '',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (_dailyLimit != null)
                  Expanded(
                    child: Text(
                      'لين $_dailyLimit مهام في اليوم',
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                else
                  const Spacer(),
                FilledButton.icon(
                  key: const ValueKey('task-start'),
                  style: FilledButton.styleFrom(
                    backgroundColor: ChatFlexColors.orange,
                  ),
                  onPressed: _starting ? null : _start,
                  icon: _starting
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_rounded),
                  label: const Text('ابدا'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.task,
    required this.onAnswer,
    required this.onCancel,
    required this.onOpenChat,
  });

  final Map<String, dynamic> task;
  final void Function(bool yes) onAnswer;
  final VoidCallback onCancel;
  final VoidCallback? onOpenChat;

  static const _labels = {
    'queued': ('في الدور', Icons.schedule_rounded, Colors.blueGrey),
    'running': ('تخدم توا', Icons.autorenew_rounded, ChatFlexColors.orange),
    'waiting': ('تستنى موافقتك', Icons.pan_tool_alt_rounded, Colors.amber),
    'done': ('خلصت', Icons.check_circle_rounded, Colors.green),
    'failed': ('ما كملتش', Icons.error_outline_rounded, Colors.redAccent),
    'cancelled': ('موقوفة', Icons.stop_circle_outlined, Colors.grey),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = task['status'] as String? ?? 'queued';
    final (label, icon, color) = _labels[status] ?? _labels['queued']!;
    final working = status == 'queued' || status == 'running';
    final steps = (task['steps'] as int?) ?? 0;
    final maxSteps = (task['max_steps'] as int?) ?? 24;
    return Card(
      key: ValueKey('task-${task['id']}'),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onOpenChat,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(color: color),
                  ),
                  const Spacer(),
                  if (working || status == 'waiting')
                    TextButton(
                      onPressed: onCancel,
                      child: const Text('وقّفها'),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                task['goal'] as String? ?? '',
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if ((task['activity'] as String?)?.isNotEmpty == true) ...[
                const SizedBox(height: 6),
                Text(
                  task['activity'] as String,
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (working) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    minHeight: 6,
                    color: ChatFlexColors.orange,
                    value: status == 'queued' && steps == 0
                        ? null
                        : (steps / maxSteps).clamp(0.05, 0.95),
                  ),
                ),
              ],
              if (status == 'waiting') ...[
                const SizedBox(height: 10),
                Text(
                  task['question'] as String? ?? '',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilledButton(
                      key: ValueKey('task-yes-${task['id']}'),
                      style: FilledButton.styleFrom(
                        backgroundColor: ChatFlexColors.orange,
                      ),
                      onPressed: () => onAnswer(true),
                      child: const Text('إيه، كمّل'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: ValueKey('task-no-${task['id']}'),
                      onPressed: () => onAnswer(false),
                      child: const Text('لا'),
                    ),
                  ],
                ),
              ],
              if (status == 'done' && onOpenChat != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: onOpenChat,
                    icon: const Icon(Icons.article_outlined),
                    label: const Text('شوف التقرير'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
