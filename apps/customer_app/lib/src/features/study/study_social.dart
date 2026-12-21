import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../safety/player_menu.dart';
import 'study_common.dart';

/// Asks for the nickname (and city, school) shown in challenges and on the
/// honour board. Returns true when saved.
Future<bool> editStudyProfile(
  BuildContext context,
  ChatFlexApiClient api, {
  Map<String, dynamic>? current,
  List<String> cities = const [],
}) async {
  final nickname = TextEditingController(text: current?['nickname'] as String?);
  final school = TextEditingController(text: current?['school'] as String?);
  String? city = current?['city'] as String?;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(context, 'اسمك في لوحة الشرف', 'Your name on the board'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                context,
                'اختار اسم مستعار. اسمك الحقيقي ما يبانش لحد.',
                'Pick a nickname. Your real name is never shown.',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('profile-nickname'),
              controller: nickname,
              maxLength: 24,
              decoration: InputDecoration(
                labelText: tr(context, 'الاسم المستعار', 'Nickname'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (cities.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: city,
                decoration: InputDecoration(
                  labelText: tr(context, 'مدينتك', 'Your city'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final c in cities)
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (c) => setSheet(() => city = c),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: school,
              maxLength: 80,
              decoration: InputDecoration(
                labelText: tr(
                  context,
                  'مدرستك ولا جامعتك (اختياري)',
                  'School (optional)',
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            FilledButton(
              key: const ValueKey('profile-save'),
              onPressed: () async {
                try {
                  await api.studySaveProfile(
                    nickname: nickname.text.trim(),
                    city: city,
                    school: school.text.trim().isEmpty
                        ? null
                        : school.text.trim(),
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(studyError(context, e))),
                    );
                  }
                }
              },
              child: Text(tr(context, 'حفظ', 'Save')),
            ),
          ],
        ),
      ),
    ),
  );
  return saved == true;
}

/// «لوحة الشرف»: this week's points (right answers) for everyone, the
/// student's city or school. Nicknames only.
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  String _scope = 'all';
  Map<String, dynamic>? _board;
  List<String> _cities = const [];
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
    widget.api.studyProfile().then((r) {
      if (!mounted) return;
      _cities = ((r['meta'] as Map?)?['cities'] as List? ?? const [])
          .cast<String>();
      if (r['data'] == null) _editProfile();
    }, onError: (_) {});
  }

  Future<void> _load() async {
    try {
      final board = await widget.api.studyLeaderboard(_scope);
      if (mounted) setState(() => (_board = board, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _editProfile() async {
    final saved = await editStudyProfile(
      context,
      widget.api,
      current: (_board?['profile'] as Map?)?.cast<String, dynamic>(),
      cities: _cities,
    );
    if (saved) _load();
  }

  @override
  Widget build(BuildContext context) {
    final top = ((_board?['top'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final me = (_board?['me'] as Map?)?.cast<String, dynamic>();
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'لوحة الشرف 🏆', 'Honour board 🏆')),
        actions: [
          IconButton(
            tooltip: tr(context, 'اسمي ومدينتي', 'My name and city'),
            onPressed: _editProfile,
            icon: const Icon(Icons.badge_rounded),
          ),
          IconButton(
            key: const ValueKey('blocked-players'),
            tooltip: tr(context, 'المحظورين', 'Blocked people'),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BlockedPlayersScreen(api: widget.api),
                ),
              );
              _load();
            },
            icon: const Icon(Icons.block_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'all',
                  label: Text(tr(context, 'ليبيا', 'Libya')),
                ),
                ButtonSegment(
                  value: 'city',
                  label: Text(tr(context, 'مدينتي', 'My city')),
                ),
                ButtonSegment(
                  value: 'school',
                  label: Text(tr(context, 'مدرستي', 'My school')),
                ),
              ],
              selected: {_scope},
              onSelectionChanged: (v) {
                setState(() => _scope = v.first);
                _load();
              },
            ),
          ),
          if (me != null)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              color: ChatFlexColors.orange.withValues(alpha: .12),
              child: ListTile(
                leading: const Icon(
                  Icons.person_pin_rounded,
                  color: ChatFlexColors.orange,
                ),
                title: Text(
                  tr(
                    context,
                    'ترتيبك: ${me['rank']}',
                    'Your rank: ${me['rank']}',
                  ),
                ),
                trailing: Text(
                  tr(context, '${me['points']} نقطة', '${me['points']} pts'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          Expanded(
            child: _board == null
                ? Center(
                    child: _error == null
                        ? const CircularProgressIndicator()
                        : Text(studyError(context, _error!)),
                  )
                : top.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        tr(
                          context,
                          'ما فيش حد هالأسبوع لين توا. دير امتحان وكون الأول! 🥇',
                          'Nobody yet this week. Take an exam and be first! 🥇',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      key: const ValueKey('leaderboard'),
                      padding: const EdgeInsets.all(12),
                      itemCount: top.length,
                      itemBuilder: (context, i) {
                        final row = top[i];
                        final rank = row['rank'] as int;
                        return Card(
                          color: row['me'] == true
                              ? ChatFlexColors.orange.withValues(alpha: .1)
                              : null,
                          child: ListTile(
                            leading: SizedBox(
                              width: 36,
                              child: Center(
                                child: Text(
                                  rank <= 3
                                      ? ['🥇', '🥈', '🥉'][rank - 1]
                                      : '$rank',
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            title: Text(row['nickname'] as String? ?? ''),
                            subtitle: row['city'] == null
                                ? null
                                : Text(row['city'] as String),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${row['points']}',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (row['player'] is String)
                                  PlayerMenu(
                                    api: widget.api,
                                    player: row['player'] as String,
                                    nickname: row['nickname'] as String? ?? '',
                                    onBlocked: _load,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              tr(
                context,
                'النقاط = الأجوبة الصحيحة في امتحاناتك هالأسبوع. تبدا من جديد كل سبت.',
                'Points = right answers this week. Resets every Saturday.',
              ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// A challenge: its code to share and everyone's result, best first.
class ChallengeScreen extends StatefulWidget {
  const ChallengeScreen({
    super.key,
    required this.api,
    required this.challenge,
  });

  final ChatFlexApiClient api;
  final Map<String, dynamic> challenge;

  @override
  State<ChallengeScreen> createState() => _ChallengeScreenState();
}

class _ChallengeScreenState extends State<ChallengeScreen> {
  late Map<String, dynamic> _challenge = widget.challenge;

  Future<void> _refresh() async {
    try {
      final fresh = await widget.api.studyChallenge(
        _challenge['code'] as String,
      );
      if (mounted) setState(() => _challenge = fresh);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final players = ((_challenge['players'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final code = _challenge['code'] as String;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'تحدّى صاحبك ⚔️', 'Challenge a friend ⚔️')),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              '${_challenge['subject_name']} · ${_challenge['topic']}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            Center(
              child: SelectableText(
                code,
                key: const ValueKey('challenge-code'),
                style: const TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 6,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            tr(context, 'تنسخ الكود', 'Code copied'),
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: Text(tr(context, 'انسخ', 'Copy')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => SharePlus.instance.share(
                      ShareParams(text: _challenge['share'] as String? ?? code),
                    ),
                    icon: const Icon(Icons.share_rounded),
                    label: Text(tr(context, 'ابعت لصاحبك', 'Send to a friend')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              tr(context, 'النتايج', 'Results'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < players.length; i++)
              Card(
                color: players[i]['me'] == true
                    ? ChatFlexColors.orange.withValues(alpha: .1)
                    : null,
                child: ListTile(
                  leading: Text(
                    players[i]['score'] == null
                        ? '⏳'
                        : i < 3
                        ? ['🥇', '🥈', '🥉'][i]
                        : '${i + 1}',
                    style: const TextStyle(fontSize: 22),
                  ),
                  title: Text(players[i]['nickname'] as String? ?? ''),
                  subtitle: players[i]['seconds'] == null
                      ? null
                      : Text(
                          tr(
                            context,
                            '${players[i]['seconds']} ثانية',
                            '${players[i]['seconds']} s',
                          ),
                        ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        players[i]['score'] == null
                            ? tr(context, 'ما كملش', 'Not done')
                            : '${players[i]['score']}/${players[i]['total']}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      if (players[i]['player'] is String)
                        PlayerMenu(
                          api: widget.api,
                          player: players[i]['player'] as String,
                          nickname: players[i]['nickname'] as String? ?? '',
                          onBlocked: _refresh,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// «لوحة ولي الأمر»: a parent follows a child's week after the child shares a
/// code; the student side makes the code and can take access back.
class ParentScreen extends StatefulWidget {
  const ParentScreen({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<ParentScreen> createState() => _ParentScreenState();
}

class _ParentScreenState extends State<ParentScreen> {
  final _code = TextEditingController();
  List<Map<String, dynamic>>? _children;
  List<Map<String, dynamic>> _guardians = const [];
  String? _myCode;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        widget.api.studyChildren(),
        widget.api.studyGuardians(),
      ]);
      if (mounted)
        setState(() => (_children = results[0], _guardians = results[1]));
    } catch (e) {
      if (mounted) setState(() => _children = const []);
    }
  }

  Future<void> _add() async {
    try {
      final children = await widget.api.studyAddChild(_code.text.trim());
      _code.clear();
      if (mounted) setState(() => _children = children);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(studyError(context, e))));
      }
    }
  }

  Future<void> _share() async {
    try {
      final code = await widget.api.studyParentCode();
      if (mounted) setState(() => _myCode = code['code'] as String);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(studyError(context, e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr(context, 'ولي الأمر', 'Parents')),
          bottom: TabBar(
            tabs: [
              Tab(text: tr(context, 'أنا ولي أمر', "I'm a parent")),
              Tab(text: tr(context, 'شارك مع أهلي', 'Share with parents')),
            ],
          ),
        ),
        body: TabBarView(children: [_parent(context), _student(context)]),
      ),
    );
  }

  Widget _parent(BuildContext context) {
    final children = _children;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('child-code'),
                controller: _code,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  hintText: tr(
                    context,
                    'كود ولدك ولا بنتك',
                    "Your child's code",
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey('child-add'),
              onPressed: _add,
              child: Text(tr(context, 'أضف', 'Add')),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            context,
            'الطالب يعمل الكود من وضع الدراسة ← ولي الأمر ← «شارك مع أهلي».',
            'The student makes the code in Study mode → Parents → Share.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        if (children == null)
          const Center(child: CircularProgressIndicator())
        else
          for (final child in children) _childCard(context, child),
      ],
    );
  }

  Widget _childCard(BuildContext context, Map<String, dynamic> child) {
    final week = (child['week'] as Map).cast<String, dynamic>();
    final subjects = ((week['subjects'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final plan = (week['plan'] as Map?)?.cast<String, dynamic>();
    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
    return Card(
      key: ValueKey('child-${child['id']}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.school_rounded, color: ChatFlexColors.orange),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    child['name'] as String? ?? '',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                ),
                Text(tr(context, 'آخر 7 أيام', 'Last 7 days')),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                stat('${week['quizzes']}', tr(context, 'امتحانات', 'exams')),
                stat(
                  week['percent'] == null ? '—' : '${week['percent']}%',
                  tr(context, 'المعدّل', 'average'),
                ),
                stat(
                  '🔥 ${week['streak']}',
                  tr(context, 'أيام ورا بعض', 'streak'),
                ),
                stat(
                  '${week['minutes']}',
                  tr(context, 'دقيقة امتحانات', 'exam minutes'),
                ),
              ],
            ),
            if (subjects.isNotEmpty) ...[
              const Divider(height: 24),
              for (final s in subjects)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          StudySubject.of(s['subject'] as String?)
                              .name(context),
                        ),
                      ),
                      Text('${s['percent']}% · ${s['quizzes']}'),
                    ],
                  ),
                ),
            ],
            if (plan != null) ...[
              const Divider(height: 24),
              Text(
                tr(
                  context,
                  'خطة المذاكرة: كمّل ${plan['done']} من ${plan['due']} يوم · الامتحان ${plan['exam_date']}',
                  'Plan: ${plan['done']} of ${plan['due']} days done · exam ${plan['exam_date']}',
                ),
              ),
            ],
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () async {
                  await widget.api.studyRemoveChild(child['id'] as int);
                  _load();
                },
                child: Text(tr(context, 'شيل', 'Remove')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _student(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tr(
            context,
            'تبي بوك ولا أمك يتابعوا مذاكرتك؟ اعمل كود وابعتهولهم. يشوفوا أرقامك بس (الامتحانات والمعدّل والخطة)، مش محادثاتك.',
            'Let a parent follow your study numbers (not your chats) with a code.',
          ),
          style: const TextStyle(height: 1.5),
        ),
        const SizedBox(height: 14),
        if (_myCode != null)
          Center(
            child: SelectableText(
              _myCode!,
              key: const ValueKey('parent-code'),
              style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w900,
                letterSpacing: 5,
              ),
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('parent-code-make'),
          onPressed: _share,
          icon: const Icon(Icons.key_rounded),
          label: Text(
            tr(
              context,
              'اعمل كود (يخدم يوم واحد)',
              'Make a code (valid one day)',
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (_guardians.isNotEmpty) ...[
          Text(
            tr(context, 'اللي يتابعوك', 'Following you'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final g in _guardians)
            ListTile(
              leading: const Icon(Icons.family_restroom_rounded),
              title: Text(g['name'] as String? ?? ''),
              trailing: TextButton(
                onPressed: () async {
                  await widget.api.studyRemoveGuardian(g['id'] as int);
                  _load();
                },
                child: Text(tr(context, 'وقّف', 'Stop')),
              ),
            ),
        ],
      ],
    );
  }
}
