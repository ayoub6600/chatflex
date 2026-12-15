import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'study_common.dart';

String _status(BuildContext context, String? status) => switch (status) {
  'requested' => tr(context, 'مستني رد المدرّس', 'Waiting for teacher'),
  'accepted' => tr(context, 'المدرّس وافق ✅', 'Accepted ✅'),
  'declined' => tr(context, 'المدرّس مش فاضي', 'Declined'),
  'cancelled' => tr(context, 'ملغي', 'Cancelled'),
  'done' => tr(context, 'الدرس خلص', 'Done'),
  'pending' => tr(context, 'طلبك قيد المراجعة', 'Under review'),
  'approved' => tr(context, 'مقبول ✅', 'Approved ✅'),
  'suspended' => tr(context, 'موقوف', 'Suspended'),
  _ => status ?? '',
};

Future<void> _whatsApp(String phone) => launchUrl(
  Uri.parse('https://wa.me/${phone.replaceAll(RegExp(r'[^0-9]'), '')}'),
  mode: LaunchMode.externalApplication,
);

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// «مدرّسين ليبيين»: teachers checked by ChatFlex. Ask for a lesson; their
/// number shows once they accept.
class TutorsScreen extends StatefulWidget {
  const TutorsScreen({super.key, required this.api, this.grade, this.subject});

  final ChatFlexApiClient api;
  final String? grade;
  final String? subject;

  @override
  State<TutorsScreen> createState() => _TutorsScreenState();
}

class _TutorsScreenState extends State<TutorsScreen> {
  late String? _subject = widget.subject;
  String? _city;
  List<String> _cities = const [];
  List<Map<String, dynamic>>? _tutors;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final query = [
      if (_subject != null) 'subject=$_subject',
      if (_city != null) 'city=${Uri.encodeQueryComponent(_city!)}',
    ].join('&');
    try {
      final data = await widget.api.study(
        'GET',
        '/tutors?$query',
      ) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _cities = (data['cities'] as List).cast<String>();
        _tutors = (data['tutors'] as List).cast<Map<String, dynamic>>();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _book(Map<String, dynamic> tutor) async {
    final subjects = (tutor['subjects'] as List).cast<String>();
    var subject = subjects.contains(_subject) ? _subject! : subjects.first;
    var minutes = 60;
    final message = TextEditingController();
    final when = TextEditingController();
    final price = (tutor['price_lyd'] as num).toDouble();
    final booked = await showModalBottomSheet<bool>(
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
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(
                    context,
                    'اطلب درس من ${tutor['name']}',
                    'Ask ${tutor['name']} for a lesson',
                  ),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final s in subjects)
                      ChoiceChip(
                        label: Text(StudySubject.of(s).name(context)),
                        selected: subject == s,
                        onSelected: (_) => setSheet(() => subject = s),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<int>(
                  segments: [
                    for (final m in const [30, 60, 90, 120])
                      ButtonSegment(
                        value: m,
                        label: Text(tr(context, '$m د', '$m min')),
                      ),
                  ],
                  selected: {minutes},
                  onSelectionChanged: (s) => setSheet(() => minutes = s.first),
                ),
                const SizedBox(height: 6),
                Text(
                  tr(
                    context,
                    'السعر: ${(price * minutes / 60).toStringAsFixed(0)} د.ل، تدفعه للمدرّس مباشرة.',
                    'Price: ${(price * minutes / 60).toStringAsFixed(0)} LYD, paid to the teacher.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('booking-when'),
                  controller: when,
                  maxLength: 80,
                  decoration: InputDecoration(
                    labelText: tr(context, 'وقتك المناسب', 'When suits you'),
                    hintText: tr(
                      context,
                      'مثلاً: السبت بعد العصر',
                      'e.g. Saturday afternoon',
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                TextField(
                  key: const ValueKey('booking-message'),
                  controller: message,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: tr(
                      context,
                      'شن تبي تراجع؟',
                      'What do you need?',
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                FilledButton(
                  key: const ValueKey('booking-send'),
                  onPressed: () async {
                    try {
                      await widget.api.study(
                        'POST',
                        '/tutors/${tutor['id']}/bookings',
                        body: {
                          'subject': subject,
                          'grade': ?widget.grade,
                          'message': message.text.trim(),
                          if (when.text.trim().isNotEmpty)
                            'when_text': when.text.trim(),
                          'minutes': minutes,
                        },
                      );
                      if (context.mounted) Navigator.pop(context, true);
                    } catch (e) {
                      if (context.mounted) {
                        _snack(context, studyError(context, e));
                      }
                    }
                  },
                  child: Text(tr(context, 'ابعت الطلب', 'Send request')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (booked == true && mounted) {
      _snack(
        context,
        tr(
          context,
          'وصل طلبك! أول ما يوافق يبانلك رقمه في «دروسي».',
          'Sent! Their number shows in My lessons once they accept.',
        ),
      );
    }
  }

  void _open(Widget screen) =>
      Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final tutors = _tutors;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'مدرّسين ليبيين', 'Libyan teachers')),
        actions: [
          TextButton(
            key: const ValueKey('tutors-my-lessons'),
            onPressed: () => _open(MyLessonsScreen(api: widget.api)),
            child: Text(tr(context, 'دروسي', 'My lessons')),
          ),
          IconButton(
            key: const ValueKey('tutors-teach'),
            tooltip: tr(context, 'أنا مدرّس', "I'm a teacher"),
            onPressed: () => _open(TutorDashboard(api: widget.api)),
            icon: const Icon(Icons.co_present_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: ChatFlexColors.orange,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(tr(context, 'كل المواد', 'All')),
                      selected: _subject == null,
                      onSelected: (_) {
                        setState(() => _subject = null);
                        _load();
                      },
                    ),
                  ),
                  for (final s in StudySubject.all)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        avatar: Icon(s.icon, size: 16, color: s.color),
                        label: Text(s.name(context)),
                        selected: _subject == s.id,
                        onSelected: (_) {
                          setState(() => _subject = s.id);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (_cities.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                initialValue: _city,
                decoration: InputDecoration(
                  labelText: tr(context, 'المدينة', 'City'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(tr(context, 'كل المدن', 'All cities')),
                  ),
                  for (final c in _cities)
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (c) {
                  setState(() => _city = c);
                  _load();
                },
              ),
            ],
            const SizedBox(height: 12),
            if (_error != null && tutors == null)
              Text(studyError(context, _error!), textAlign: TextAlign.center)
            else if (tutors == null)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (tutors.isEmpty)
              Padding(
                key: const ValueKey('tutors-empty'),
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr(
                    context,
                    'لسه ما فيش مدرّسين للاختيار هذا. لو انت مدرّس، سجّل من فوق 👆',
                    'No teachers here yet. Teachers can join from the top.',
                  ),
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final t in tutors) _tutorCard(context, t),
          ],
        ),
      ),
    );
  }

  Widget _tutorCard(BuildContext context, Map<String, dynamic> t) {
    final rating = t['rating'] as num?;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: ChatFlexColors.orange.withValues(alpha: .15),
                  child: Text(
                    (t['name'] as String).characters.first,
                    style: const TextStyle(color: ChatFlexColors.orange),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t['name'] as String,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        [
                          t['city'],
                          if (rating != null)
                            '★ $rating (${t['ratings']})'
                          else
                            tr(context, 'جديد', 'New'),
                          tr(
                            context,
                            '${t['lessons']} درس',
                            '${t['lessons']} lessons',
                          ),
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Text(
                  tr(
                    context,
                    '${(t['price_lyd'] as num).toStringAsFixed(0)} د.ل/ساعة',
                    '${(t['price_lyd'] as num).toStringAsFixed(0)} LYD/h',
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: ChatFlexColors.orange,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(t['bio'] as String? ?? ''),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in (t['subjects'] as List).cast<String>())
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(StudySubject.of(s).name(context)),
                  ),
                if (t['online'] == true)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.videocam_outlined, size: 16),
                    label: Text(tr(context, 'أونلاين', 'Online')),
                  ),
                if (t['in_person'] == true)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.home_outlined, size: 16),
                    label: Text(tr(context, 'حضوري', 'In person')),
                  ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(
                key: ValueKey('tutor-book-${t['id']}'),
                onPressed: () => _book(t),
                child: Text(tr(context, 'اطلب درس', 'Ask for a lesson')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The student's lesson requests: the teacher's number once accepted, cancel,
/// and a rating after the lesson.
class MyLessonsScreen extends StatefulWidget {
  const MyLessonsScreen({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<MyLessonsScreen> createState() => _MyLessonsScreenState();
}

class _MyLessonsScreenState extends State<MyLessonsScreen> {
  List<Map<String, dynamic>>? _lessons;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.api.study('GET', '/bookings') as List;
      if (mounted) {
        setState(() => _lessons = list.cast<Map<String, dynamic>>());
      }
    } catch (_) {}
  }

  Future<void> _act(int id, Map<String, Object> body) async {
    try {
      await widget.api.study('PATCH', '/bookings/$id', body: body);
      _load();
    } catch (e) {
      if (mounted) _snack(context, studyError(context, e));
    }
  }

  Future<void> _rate(int id) async {
    var stars = 5;
    final review = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(tr(context, 'قيّم الدرس', 'Rate the lesson')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      key: ValueKey('star-$i'),
                      onPressed: () => setDialog(() => stars = i),
                      icon: Icon(
                        i <= stars
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: const Color(0xFFF59E0B),
                      ),
                    ),
                ],
              ),
              TextField(
                controller: review,
                maxLength: 300,
                decoration: InputDecoration(
                  hintText: tr(context, 'كلمة على الدرس', 'A word about it'),
                ),
              ),
            ],
          ),
          actions: [
            FilledButton(
              key: const ValueKey('rate-send'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr(context, 'ابعت', 'Send')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await _act(id, {
        'action': 'rate',
        'rating': stars,
        if (review.text.trim().isNotEmpty) 'review': review.text.trim(),
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lessons = _lessons;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'دروسي', 'My lessons'))),
      body: lessons == null
          ? const Center(child: CircularProgressIndicator())
          : lessons.isEmpty
          ? Center(
              child: Text(tr(context, 'ما عندكش دروس لسه.', 'No lessons yet.')),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final b in lessons)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${(b['tutor'] as Map)['name']} · ${StudySubject.of(b['subject'] as String?).name(context)}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(_status(context, b['status'] as String?)),
                          Text(
                            tr(
                              context,
                              '${b['minutes']} دقيقة · ${(b['price_lyd'] as num).toStringAsFixed(0)} د.ل',
                              '${b['minutes']} min · ${(b['price_lyd'] as num).toStringAsFixed(0)} LYD',
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              if ((b['tutor'] as Map)['phone']
                                  case final String phone)
                                FilledButton.icon(
                                  key: ValueKey('lesson-whatsapp-${b['id']}'),
                                  onPressed: () => _whatsApp(phone),
                                  icon: const Icon(Icons.chat_outlined),
                                  label: Text(
                                    tr(context, 'كلّمه واتساب', 'WhatsApp'),
                                  ),
                                ),
                              if (b['status'] == 'requested' ||
                                  b['status'] == 'accepted')
                                TextButton(
                                  onPressed: () => _act(b['id'] as int, {
                                    'action': 'cancel',
                                  }),
                                  child: Text(tr(context, 'ألغي', 'Cancel')),
                                ),
                              if (b['status'] == 'done' && b['rating'] == null)
                                TextButton.icon(
                                  key: ValueKey('lesson-rate-${b['id']}'),
                                  onPressed: () => _rate(b['id'] as int),
                                  icon: const Icon(Icons.star_outline_rounded),
                                  label: Text(tr(context, 'قيّم', 'Rate')),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// «أنا مدرّس»: apply, then answer lesson requests.
class TutorDashboard extends StatefulWidget {
  const TutorDashboard({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<TutorDashboard> createState() => _TutorDashboardState();
}

class _TutorDashboardState extends State<TutorDashboard> {
  Map<String, dynamic>? _data;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data =
          await widget.api.study('GET', '/tutors/me') as Map<String, dynamic>;
      if (mounted) {
        setState(() => (_data = data, _editing = data['tutor'] == null));
      }
    } catch (_) {}
  }

  Future<void> _act(int id, String action) async {
    try {
      await widget.api.study(
        'PATCH',
        '/bookings/$id',
        body: {'action': action},
      );
      _load();
    } catch (e) {
      if (mounted) _snack(context, studyError(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final tutor = (data?['tutor'] as Map?)?.cast<String, dynamic>();
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'أنا مدرّس', "I'm a teacher")),
        actions: [
          if (tutor != null && !_editing)
            IconButton(
              tooltip: tr(context, 'عدّل ملفي', 'Edit profile'),
              onPressed: () => setState(() => _editing = true),
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: data == null
          ? const Center(child: CircularProgressIndicator())
          : _editing
          ? _TutorForm(
              api: widget.api,
              current: tutor,
              percent: (data['commission_percent'] as num).toDouble(),
              onSaved: _load,
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    title: Text(tutor!['name'] as String),
                    subtitle: Text(
                      _status(context, tutor['status'] as String?),
                    ),
                    trailing: Text(
                      tr(
                        context,
                        'عمولة عليك: ${(data['owed_lyd'] as num).toStringAsFixed(0)} د.ل',
                        'Commission due: ${(data['owed_lyd'] as num).toStringAsFixed(0)} LYD',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(context, 'طلبات الدروس', 'Lesson requests'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final b
                    in (data['bookings'] as List).cast<Map<String, dynamic>>())
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${(b['student'] as Map)['name']} · ${StudySubject.of(b['subject'] as String?).name(context)} · ${b['minutes']} د',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          if (b['when_text'] != null)
                            Text('🕒 ${b['when_text']}'),
                          Text(b['message'] as String? ?? ''),
                          Text(
                            _status(context, b['status'] as String?),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (b['status'] == 'requested') ...[
                                FilledButton(
                                  key: ValueKey('tutor-accept-${b['id']}'),
                                  onPressed: () =>
                                      _act(b['id'] as int, 'accept'),
                                  child: Text(tr(context, 'موافق', 'Accept')),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      _act(b['id'] as int, 'decline'),
                                  child: Text(
                                    tr(context, 'مش فاضي', 'Decline'),
                                  ),
                                ),
                              ],
                              if (b['status'] == 'accepted')
                                FilledButton.tonal(
                                  onPressed: () => _act(b['id'] as int, 'done'),
                                  child: Text(
                                    tr(context, 'الدرس خلص', 'Lesson done'),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _TutorForm extends StatefulWidget {
  const _TutorForm({
    required this.api,
    required this.current,
    required this.percent,
    required this.onSaved,
  });

  final ChatFlexApiClient api;
  final Map<String, dynamic>? current;
  final double percent;
  final VoidCallback onSaved;

  @override
  State<_TutorForm> createState() => _TutorFormState();
}

class _TutorFormState extends State<_TutorForm> {
  late final _name = TextEditingController(
    text: widget.current?['name'] as String?,
  );
  late final _bio = TextEditingController(
    text: widget.current?['bio'] as String?,
  );
  late final _price = TextEditingController(
    text: (widget.current?['price_lyd'] as num?)?.toStringAsFixed(0),
  );
  late final _phone = TextEditingController(
    text: widget.current?['phone'] as String?,
  );
  late final Set<String> _subjects = {
    ...((widget.current?['subjects'] as List?) ?? const []).cast<String>(),
  };
  late final Set<String> _grades = {
    ...((widget.current?['grades'] as List?) ?? const []).cast<String>(),
  };
  late String? _city = widget.current?['city'] as String?;
  late bool _online = widget.current?['online'] as bool? ?? true;
  late bool _inPerson = widget.current?['in_person'] as bool? ?? false;
  bool _terms = false;
  List<String> _cities = const [];

  @override
  void initState() {
    super.initState();
    widget.api.studyProfile().then((p) {
      final cities = ((p['meta'] as Map?)?['cities'] as List?)?.cast<String>();
      if (mounted && cities != null) setState(() => _cities = cities);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    _price.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await widget.api.study(
        'PUT',
        '/tutors/me',
        body: {
          'name': _name.text.trim(),
          'bio': _bio.text.trim(),
          'subjects': _subjects.toList(),
          'grades': _grades.toList(),
          'city': _city,
          'price_lyd': num.tryParse(_price.text.trim()) ?? 0,
          'online': _online,
          'in_person': _inPerson,
          'phone': _phone.text.replaceAll(' ', ''),
          'accept_terms': _terms,
        },
      );
      if (!mounted) return;
      _snack(
        context,
        tr(
          context,
          'وصل طلبك. نراجعوه ونبلغوك أول ما يتقبل.',
          "Sent. We'll tell you once approved.",
        ),
      );
      widget.onSaved();
    } catch (e) {
      if (mounted) _snack(context, studyError(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration field(String ar, String en) => InputDecoration(
      labelText: tr(context, ar, en),
      border: const OutlineInputBorder(),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tr(
            context,
            'سجّل كمدرّس: الطلبة يشوفوا ملفك ويطلبوا دروس. رقمك يبان بس للطالب اللي توافق عليه.',
            'Join as a teacher. Your number shows only to students you accept.',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('tutor-name'),
          controller: _name,
          maxLength: 60,
          decoration: field('اسمك زي ما يبان للطلبة', 'Display name'),
        ),
        TextField(
          key: const ValueKey('tutor-bio'),
          controller: _bio,
          maxLength: 1200,
          minLines: 3,
          maxLines: 6,
          decoration: field('عرّف بروحك وبخبرتك', 'About you'),
        ),
        Text(tr(context, 'المواد', 'Subjects')),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in StudySubject.all)
              FilterChip(
                label: Text(s.name(context)),
                selected: _subjects.contains(s.id),
                onSelected: (on) => setState(
                  () => on ? _subjects.add(s.id) : _subjects.remove(s.id),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(tr(context, 'المراحل', 'Years')),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final g in studyGrades)
              FilterChip(
                label: Text(tr(context, g.$2, g.$3)),
                selected: _grades.contains(g.$1),
                onSelected: (on) => setState(
                  () => on ? _grades.add(g.$1) : _grades.remove(g.$1),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_cities.isNotEmpty)
          DropdownButtonFormField<String>(
            initialValue: _city,
            decoration: field('مدينتك', 'City'),
            items: [
              for (final c in _cities)
                DropdownMenuItem(value: c, child: Text(c)),
            ],
            onChanged: (c) => setState(() => _city = c),
          ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('tutor-price'),
          controller: _price,
          keyboardType: TextInputType.number,
          decoration: field('سعر الساعة بالدينار', 'Price per hour (LYD)'),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('tutor-phone'),
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: field('رقم الواتساب', 'WhatsApp number'),
        ),
        SwitchListTile(
          value: _online,
          onChanged: (v) => setState(() => _online = v),
          title: Text(tr(context, 'دروس أونلاين', 'Online lessons')),
        ),
        SwitchListTile(
          value: _inPerson,
          onChanged: (v) => setState(() => _inPerson = v),
          title: Text(tr(context, 'دروس حضوري', 'In-person lessons')),
        ),
        CheckboxListTile(
          key: const ValueKey('tutor-terms'),
          value: _terms,
          onChanged: (v) => setState(() => _terms = v ?? false),
          title: Text(
            tr(
              context,
              'نتعهد نتعامل باحترام، ودروس الطلبة الصغار تكون بعلم أهلهم، وعمولة شات فليكس ${widget.percent.toStringAsFixed(0)}% من كل درس يخلص.',
              'I agree to respectful conduct, parents informed for minors, and a ${widget.percent.toStringAsFixed(0)}% commission per finished lesson.',
            ),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const ValueKey('tutor-save'),
          onPressed: _save,
          child: Text(tr(context, 'ابعت للمراجعة', 'Send for review')),
        ),
      ],
    );
  }
}

/// Owner: approve teachers, suspend, and mark commission received.
class OwnerTutorsScreen extends StatefulWidget {
  const OwnerTutorsScreen({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<OwnerTutorsScreen> createState() => _OwnerTutorsScreenState();
}

class _OwnerTutorsScreenState extends State<OwnerTutorsScreen> {
  Map<String, dynamic>? _data;

  @override
  void initState() {
    super.initState();
    _act(null, null);
  }

  Future<void> _act(int? id, String? action) async {
    try {
      final data = id == null
          ? await widget.api.study('GET', '/admin/tutors')
          : await widget.api.study(
              'PATCH',
              '/admin/tutors/$id',
              body: {'action': action},
            );
      if (mounted) setState(() => _data = data as Map<String, dynamic>);
    } catch (e) {
      if (mounted) _snack(context, studyError(context, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'إدارة المدرّسين', 'Teachers'))),
      body: data == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  tr(
                    context,
                    'عمولة مستحقة على كل المدرّسين: ${(data['owed_total_lyd'] as num).toStringAsFixed(0)} د.ل',
                    'Commission due: ${(data['owed_total_lyd'] as num).toStringAsFixed(0)} LYD',
                  ),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final t
                    in (data['tutors'] as List).cast<Map<String, dynamic>>())
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${t['name']} · ${t['city']} · ${_status(context, t['status'] as String?)}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(t['bio'] as String? ?? ''),
                          Text(
                            '${t['phone']} · ${(t['price_lyd'] as num).toStringAsFixed(0)} د.ل · ${tr(context, 'عليه', 'owes')} ${(t['owed_lyd'] as num).toStringAsFixed(0)} د.ل',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (t['status'] != 'approved')
                                FilledButton(
                                  onPressed: () =>
                                      _act(t['id'] as int, 'approve'),
                                  child: Text(tr(context, 'اقبله', 'Approve')),
                                ),
                              if (t['status'] != 'suspended')
                                TextButton(
                                  onPressed: () =>
                                      _act(t['id'] as int, 'suspend'),
                                  child: Text(tr(context, 'أوقفه', 'Suspend')),
                                ),
                              if ((t['owed_lyd'] as num) > 0)
                                TextButton(
                                  onPressed: () =>
                                      _act(t['id'] as int, 'commission_paid'),
                                  child: Text(
                                    tr(
                                      context,
                                      'استلمت العمولة',
                                      'Commission received',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
