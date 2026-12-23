import 'package:flutter/material.dart';

import 'console_api.dart';
import 'console_text.dart';
import 'widgets.dart';

/// «تدريب نانو ليبو»: review the pictures customers agreed to share, start a
/// training run, and pick the better pictures in a blind side-by-side before a
/// new version replaces the current one.
class NanoLiboTraining extends StatefulWidget {
  const NanoLiboTraining({super.key, required this.api});
  final ConsoleApi api;

  @override
  State<NanoLiboTraining> createState() => _NanoLiboTrainingState();
}

class _NanoLiboTrainingState extends State<NanoLiboTraining> {
  late Future<Json> _samples = widget.api.nanoLiboSamples();
  late Future<Json> _training = widget.api.nanoLiboTraining();

  String _t(String arabic, String english) => context.tx.ar ? arabic : english;

  void _reload() => setState(() {
    _samples = widget.api.nanoLiboSamples();
    _training = widget.api.nanoLiboTraining();
  });

  Future<void> _do(Future<void> Function() action, {String? success}) async {
    if (await runAction(context, action, success: success) && mounted) {
      _reload();
    }
  }

  String _status(String status) => switch (status) {
    'approved' => _t('معتمدة', 'Approved'),
    'retired' => _t('متقاعدة', 'Retired'),
    'candidate' => _t('مرشّحة', 'Candidate'),
    'queued' => _t('تستنى في Kaggle', 'Waiting for Kaggle'),
    'running' => _t('تتدرّب', 'Training'),
    'done' => _t('كملت', 'Done'),
    _ => _t('فشلت', 'Failed'),
  };

  Future<void> _register() async {
    final text = await askText(
      context,
      title: _t('سجّل نسخة مرفوعة', 'Record an uploaded version'),
      label: _t(
        'رقم النسخة N (الملف nano-libo-vN.safetensors لازم يكون في الريبو الخاص)',
        'Version number N (nano-libo-vN.safetensors must be in the private repo)',
      ),
    );
    final number = int.tryParse((text ?? '').trim());
    if (number == null || number < 1) return;
    await _do(() => widget.api.registerNanoLiboVersion(number));
  }

  Future<void> _approve(Json version) async {
    final ok = await confirmAction(
      context,
      title: _t('تعتمد ${version['name']}؟', 'Approve ${version['name']}?'),
      body: _t(
        'تولّي هي اللي ترسم للزباين، والنسخة القديمة تتقاعد.',
        'It becomes the one that draws for customers, and the old version is retired.',
      ),
      action: _t('اعتمدها', 'Approve'),
    );
    if (!ok) return;
    await _do(() => widget.api.approveNanoLiboVersion(asInt(version['id'])));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Loader<Json>(
          future: _samples,
          onRetry: _reload,
          builder: (context, data) => _review(data),
        ),
        Loader<Json>(
          future: _training,
          onRetry: _reload,
          builder: (context, data) => _trainingCards(data),
        ),
      ],
    );
  }

  Widget _review(Json data) {
    final counts = (data['counts'] as Map).cast<String, dynamic>();
    final samples = (data['samples'] as List)
        .cast<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    return SectionCard(
      title: _t(
        'صور الزباين الموافقين: ${asInt(counts['pending'])} تستنى مراجعتك',
        'Pictures from customers who agreed: ${asInt(counts['pending'])} to review',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t(
              '${asInt(data['consenting_users'])} زبون مفعّل «ساعد ليبو يتعلّم من صوري» · مقبولة ${asInt(counts['approved'])} · مرفوضة ${asInt(counts['rejected'])}. ما تقبلش صورة فيها وجه حقيقي أو كتابة أو حاجة شخصية.',
              '${asInt(data['consenting_users'])} customers turned on "Help Libo learn" · approved ${asInt(counts['approved'])} · rejected ${asInt(counts['rejected'])}. Do not approve a real face, writing or anything personal.',
            ),
          ),
          const SizedBox(height: 10),
          if (samples.isEmpty)
            Text(_t('ما فيش صور تستنى.', 'Nothing to review.'))
          else ...[
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [for (final sample in samples) _sample(sample)],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('nano-libo-approve-all'),
              onPressed: () => _do(
                () => widget.api.reviewNanoLiboSamples([
                  for (final sample in samples) asInt(sample['id']),
                ], 'approve'),
              ),
              icon: const Icon(Icons.done_all),
              label: Text(
                _t(
                  'اقبل كل اللي في الصفحة (${samples.length})',
                  'Approve all on this page (${samples.length})',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sample(Json sample) {
    final id = asInt(sample['id']);
    return SizedBox(
      width: 168,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              widget.api.nanoLiboSampleUrl(id),
              width: 168,
              height: 168,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox(
                width: 168,
                height: 168,
                child: Icon(Icons.image_outlined),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${sample['caption']}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton.filledTonal(
                key: ValueKey('nano-libo-approve-$id'),
                tooltip: _t('اقبل', 'Approve'),
                onPressed: () => _do(
                  () => widget.api.reviewNanoLiboSamples([id], 'approve'),
                ),
                icon: const Icon(Icons.check),
              ),
              PopupMenuButton<String>(
                key: ValueKey('nano-libo-reject-$id'),
                tooltip: _t('ارفض وامسح', 'Reject and delete'),
                icon: const Icon(Icons.close),
                onSelected: (reason) => _do(
                  () => widget.api.reviewNanoLiboSamples(
                    [id],
                    'reject',
                    reason: reason,
                  ),
                ),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'face',
                    child: Text(_t('فيها وجه حقيقي', 'A real face')),
                  ),
                  PopupMenuItem(
                    value: 'personal',
                    child: Text(_t('حاجة شخصية', 'Personal')),
                  ),
                  PopupMenuItem(
                    value: 'text',
                    child: Text(_t('فيها كتابة', 'Has writing')),
                  ),
                  PopupMenuItem(
                    value: 'not_libyan',
                    child: Text(_t('مش ليبية', 'Not Libyan')),
                  ),
                  PopupMenuItem(
                    value: 'quality',
                    child: Text(_t('رسمة خايبة', 'Bad drawing')),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _trainingCards(Json data) {
    final due = (data['due'] as Map).cast<String, dynamic>();
    final setUp = (data['set_up'] as Map).cast<String, dynamic>();
    final versions = (data['versions'] as List)
        .cast<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final runs = (data['runs'] as List)
        .cast<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final days = due['days_since_last'];
    final missing = [
      if (setUp['hf_repo'] != true) 'CHATFLEX_NANO_LIBO_HF_REPO',
      if (setUp['hf_token'] != true) 'CHATFLEX_HF_TOKEN',
      if (setUp['trainer_token'] != true) 'CHATFLEX_NANO_LIBO_TRAIN_TOKEN',
      if (setUp['fal'] != true) 'CHATFLEX_FAL_KEY',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: _t('التدريب', 'Training'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoRow(
                _t('صور جديدة مقبولة', 'New approved pictures'),
                Text(
                  '${asInt(due['new_samples'])} / ${asInt(due['min_new_samples'])}',
                ),
              ),
              InfoRow(
                _t('أيام من آخر نسخة', 'Days since the last version'),
                Text(
                  '${days == null ? '—' : asInt(days)} / ${asInt(due['min_days'])}',
                ),
              ),
              if (missing.isNotEmpty)
                InfoRow(
                  _t('ناقص في .env', 'Missing in .env'),
                  SelectableText(missing.join(' · ')),
                ),
              InfoRow(
                'Kaggle',
                Text(
                  setUp['kaggle'] == true
                      ? _t(
                          'السيرفر يشغّل النوتبوك وحده',
                          'The server starts the notebook',
                        )
                      : _t(
                          'بعد «درّب توا» افتح النوتبوك في Kaggle واضغط Save & Run All',
                          'After "Train now", open the notebook on Kaggle and press Save & Run All',
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('nano-libo-train-now'),
                    onPressed: due['running'] == true
                        ? null
                        : () => _do(
                            widget.api.startNanoLiboTraining,
                            success: _t('التدريب تجهّز', 'Training run queued'),
                          ),
                    icon: const Icon(Icons.model_training),
                    label: Text(
                      due['running'] == true
                          ? _t('فيه تدريب شغّال', 'A run is in progress')
                          : _t('درّب توا', 'Train now'),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: _register,
                    child: Text(
                      _t('سجّل نسخة مرفوعة', 'Record an uploaded version'),
                    ),
                  ),
                ],
              ),
              for (final run in runs)
                InfoRow(
                  _t(
                    'تشغيلة ${run['id']} ← v${run['version_number']}',
                    'Run ${run['id']} → v${run['version_number']}',
                  ),
                  Text(
                    '${_status('${run['status']}')} · ${asInt(run['samples_count'])} ${_t('صورة', 'pictures')}${run['error'] == null ? '' : ' · ${run['error']}'}',
                  ),
                ),
            ],
          ),
        ),
        SectionCard(
          title: _t('النسخ', 'Versions'),
          child: versions.isEmpty
              ? Text(
                  _t(
                    'ما فيش نسخ مسجّلة. ارفع الأولى بـ upload_lora.py وسجّلها.',
                    'No versions yet. Upload the first with upload_lora.py and record it.',
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final v in versions) _version(v, setUp)],
                ),
        ),
      ],
    );
  }

  Widget _version(Json version, Json setUp) {
    final id = asInt(version['id']);
    final eval = (version['eval'] as Map).cast<String, dynamic>();
    final candidate = version['status'] == 'candidate';
    final drawn = asInt(eval['drawn']);
    final prompts = asInt(eval['prompts']);
    final score = eval.containsKey('new')
        ? _t(
            ' · اخترت الجديدة ${asInt(eval['new'])}، القديمة ${asInt(eval['old'])}، زي بعض ${asInt(eval['tie'])}',
            ' · you picked new ${asInt(eval['new'])}, old ${asInt(eval['old'])}, same ${asInt(eval['tie'])}',
          )
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoRow(
            '${version['name']}',
            Text(
              '${_status('${version['status']}')} · ${asInt(version['samples_count'])} ${_t('صورة', 'pictures')}${version['steps'] == null ? '' : ' · ${version['steps']} ${_t('خطوة', 'steps')}'}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          if (candidate || drawn > 0)
            Text(
              _t(
                'التقييم الأعمى: مرسومة $drawn/$prompts · مختارة ${asInt(eval['voted'])}$score',
                'Blind test: drawn $drawn/$prompts · picked ${asInt(eval['voted'])}$score',
              ),
            ),
          if (candidate)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (drawn < prompts)
                  OutlinedButton(
                    key: ValueKey('nano-libo-eval-start-$id'),
                    onPressed:
                        setUp['fal'] != true ||
                            version['eval_requested'] == true
                        ? null
                        : () => _do(() => widget.api.startNanoLiboEval(id)),
                    child: Text(
                      version['eval_requested'] == true
                          ? _t(
                              'قاعد يرسم الأزواج… حدّث بعد شوية',
                              'Drawing the pairs… refresh shortly',
                            )
                          : _t(
                              'ابدا التقييم الأعمى (يرسم ${prompts * 2} صورة على fal)',
                              'Start the blind test (draws ${prompts * 2} pictures on fal)',
                            ),
                    ),
                  ),
                if (drawn > 0)
                  FilledButton.tonal(
                    key: ValueKey('nano-libo-eval-open-$id'),
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => NanoLiboBlindTest(
                            api: widget.api,
                            version: id,
                            name: '${version['name']}',
                          ),
                        ),
                      );
                      if (mounted) _reload();
                    },
                    child: Text(_t('اختار الأحسن', 'Pick the better ones')),
                  ),
                FilledButton(
                  key: ValueKey('nano-libo-approve-version-$id'),
                  onPressed: eval['finished'] == true
                      ? () => _approve(version)
                      : null,
                  child: Text(_t('اعتمدها', 'Approve')),
                ),
                TextButton(
                  onPressed: () =>
                      _do(() => widget.api.retireNanoLiboVersion(id)),
                  child: Text(_t('ارفضها', 'Discard')),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The blind side-by-side: two pictures of the same prompt, no word about
/// which version drew which. The owner taps the better one.
class NanoLiboBlindTest extends StatefulWidget {
  const NanoLiboBlindTest({
    super.key,
    required this.api,
    required this.version,
    required this.name,
  });
  final ConsoleApi api;
  final int version;
  final String name;

  @override
  State<NanoLiboBlindTest> createState() => _NanoLiboBlindTestState();
}

class _NanoLiboBlindTestState extends State<NanoLiboBlindTest> {
  List<Json>? _pairs;
  int _index = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget.api
        .nanoLiboEval(widget.version)
        .then((data) {
          if (!mounted) return;
          final pairs = (data['pairs'] as List)
              .cast<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();
          final next = pairs.indexWhere((pair) => pair['picked'] == null);
          setState(() {
            _pairs = pairs;
            _index = next < 0 ? 0 : next;
          });
        })
        .catchError((_) {
          if (mounted) setState(() => _failed = true);
        });
  }

  String _t(String arabic, String english) => context.tx.ar ? arabic : english;

  Future<void> _pick(String side) async {
    final pairs = _pairs!;
    final pair = pairs[_index];
    if (!await runAction(
          context,
          () => widget.api.voteNanoLiboEval(asInt(pair['id']), side),
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      pair['picked'] = side;
      if (_index < pairs.length - 1) _index++;
    });
  }

  Widget _side(Json pair, String side, String label) {
    final picked = pair['picked'] == side;
    return Expanded(
      child: InkWell(
        key: ValueKey('nano-libo-pick-$side'),
        onTap: () => _pick(side),
        child: Column(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  width: 4,
                  color: picked
                      ? Theme.of(context).colorScheme.primary
                      : Colors.transparent,
                ),
              ),
              child: AspectRatio(
                aspectRatio: 1,
                child: Image.network(
                  widget.api.nanoLiboEvalUrl(asInt(pair['id']), side),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const Center(child: Icon(Icons.image_outlined)),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pairs = _pairs;
    final done = pairs?.where((pair) => pair['picked'] != null).length ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _t('التقييم الأعمى · ${widget.name}', 'Blind test · ${widget.name}'),
        ),
      ),
      body: pairs == null
          ? Center(
              child: _failed
                  ? Text(_t('ما قدرناش نحمّل', 'Could not load'))
                  : const CircularProgressIndicator(),
            )
          : pairs.isEmpty
          ? Center(
              child: Text(
                _t('الأزواج مازال ما ترسمتش.', 'The pairs are not drawn yet.'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  _t(
                    '${_index + 1} من ${pairs.length} · اخترت $done. اضغط على الصورة الأحسن. ما نقولولكش أي وحدة الجديدة.',
                    '${_index + 1} of ${pairs.length} · picked $done. Tap the better picture. We do not say which one is new.',
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${pairs[_index]['prompt']}',
                  textDirection: TextDirection.ltr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                // Always left then right, whatever the language, so «left» means the same on the server.
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _side(pairs[_index], 'left', 'A'),
                      const SizedBox(width: 12),
                      _side(pairs[_index], 'right', 'B'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: _index == 0
                          ? null
                          : () => setState(() => _index--),
                      child: Text(_t('اللي قبلها', 'Previous')),
                    ),
                    OutlinedButton(
                      key: const ValueKey('nano-libo-pick-tie'),
                      onPressed: () => _pick('tie'),
                      child: Text(_t('زي بعض', 'About the same')),
                    ),
                    TextButton(
                      onPressed: _index >= pairs.length - 1
                          ? null
                          : () => setState(() => _index++),
                      child: Text(_t('اللي بعدها', 'Next')),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
