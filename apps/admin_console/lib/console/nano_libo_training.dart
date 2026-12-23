import 'package:flutter/material.dart';

import 'console_api.dart';
import 'console_text.dart';
import 'widgets.dart';

String _t(BuildContext context, String arabic, String english) =>
    context.tx.ar ? arabic : english;

/// Training «نانو ليبو»: start it, follow it, choose between versions without knowing which is new,
/// and review the pictures customers agreed to share.
class NanoLiboTraining extends StatefulWidget {
  const NanoLiboTraining({super.key, required this.api});
  final ConsoleApi api;

  @override
  State<NanoLiboTraining> createState() => _NanoLiboTrainingState();
}

class _NanoLiboTrainingState extends State<NanoLiboTraining> {
  late Future<Json> _data = widget.api.nanoLiboTraining();

  void _reload() => setState(() {
    _data = widget.api.nanoLiboTraining();
  });

  Future<void> _start(String engine, {num? cost}) async {
    if (cost != null) {
      final ok = await confirmAction(
        context,
        title: _t(context, 'تدريب مدفوع على fal', 'Paid training on fal'),
        body: _t(
          context,
          'التكلفة التقريبية \$${cost.toStringAsFixed(2)}، تنخصم من رصيدك في fal. التدريب على Kaggle مجاني.',
          'About \$${cost.toStringAsFixed(2)}, taken from your fal balance. Training on Kaggle is free.',
        ),
        action: _t(context, 'موافق، درّب', 'Agree and train'),
      );
      if (!ok || !mounted) return;
    }
    await runAction(
      context,
      () => widget.api.startNanoLiboTraining(engine, costUsd: cost),
      success: _t(
        context,
        'تسجّل. يبدأ خلال 5 دقائق.',
        'Requested. It starts within 5 minutes.',
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _drawComparison(int id, num cost) async {
    final ok = await confirmAction(
      context,
      title: _t(context, 'نرسمو صور المقارنة؟', 'Draw the comparison?'),
      body: _t(
        context,
        '100 صورة على fal بحوالي \$${cost.toStringAsFixed(2)} من رصيدك.',
        '100 pictures on fal, about \$${cost.toStringAsFixed(2)} from your balance.',
      ),
      action: _t(context, 'موافق، ارسم', 'Agree and draw'),
    );
    if (!ok || !mounted) return;
    await runAction(context, () => widget.api.drawNanoLiboComparison(id, cost));
    if (mounted) _reload();
  }

  Future<void> _compare(int id) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NanoLiboComparePage(api: widget.api, id: id),
      ),
    );
    if (mounted) _reload();
  }

  String _why(Json data) => switch (data['waiting_for']) {
    'kaggle' => _t(
      context,
      'Kaggle مش مربوط توا، فالتدريب ما يبداش وحده.',
      'Kaggle is not connected, so training does not start by itself.',
    ),
    'photos' => _t(
      context,
      'يبدأ وحده لما توصل ${data['min_new']} صورة جديدة (عندنا ${data['new']}).',
      'Starts by itself at ${data['min_new']} new pictures (now ${data['new']}).',
    ),
    'days' => _t(
      context,
      'الصور كافية، ويبدأ وحده لما تكمل ${data['every_days']} يوم من آخر تدريب.',
      'Enough pictures; starts by itself ${data['every_days']} days after the last training.',
    ),
    'failures' => _t(
      context,
      'فشل 3 مرات ورا بعض، فوقف. صلّح السبب واضغط «درّب توا».',
      'It failed 3 times in a row and stopped. Fix the cause and press “Train now”.',
    ),
    _ => _t(
      context,
      'جاهز، يبدأ وحده خلال 5 دقائق.',
      'Ready; starts by itself within 5 minutes.',
    ),
  };

  String _runStatus(String status) => switch (status) {
    'queued' => _t(context, 'يستنى يبدأ', 'Waiting to start'),
    'uploading' => _t(context, 'نرفعو في الصور', 'Uploading pictures'),
    'training' => _t(context, 'يتدرّب (ياخذ ساعات)', 'Training (takes hours)'),
    'evaluating' => _t(context, 'يرسم صور المقارنة', 'Drawing the comparison'),
    'done' => _t(context, 'كمل', 'Done'),
    _ => _t(context, 'فشل', 'Failed'),
  };

  String _versionStatus(String status) => switch (status) {
    'candidate' => _t(context, 'تستنى اختيارك', 'Waiting for your choice'),
    'approved' => _t(context, 'يرسم بيها ليبو توا', 'In use now'),
    _ => _t(context, 'متروكة', 'Retired'),
  };

  @override
  Widget build(BuildContext context) => Loader<Json>(
    future: _data,
    onRetry: _reload,
    builder: (context, data) {
      final runs = (data['runs'] as List).cast<Map>();
      final versions = (data['versions'] as List).cast<Map>();
      final active = data['active'] == true;
      final enough = asInt(data['approved']) >= asInt(data['minimum']);
      final trainingUsd = (data['fal_training_usd'] as num?) ?? 0;
      final compareUsd = (data['fal_compare_usd'] as num?) ?? 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionCard(
            title: _t(context, 'تدريب نانو ليبو', 'Training Nano Libo'),
            trailing: IconButton(
              tooltip: _t(context, 'حدّث', 'Refresh'),
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InfoRow(
                  _t(context, 'صور موافق عليها', 'Approved pictures'),
                  Text(formatNumber(asInt(data['approved']))),
                ),
                InfoRow(
                  _t(context, 'جديدة ما تدرّبش عليها', 'New, not trained yet'),
                  Text(formatNumber(asInt(data['new']))),
                ),
                const SizedBox(height: 8),
                Text(
                  active
                      ? _t(
                          context,
                          'فيه تدريب شغّال توا.',
                          'A training is running.',
                        )
                      : _why(data),
                ),
                if (data['hugging_face_ready'] != true) ...[
                  const SizedBox(height: 6),
                  Text(
                    _t(
                      context,
                      'Hugging Face مش مربوط: النسخ تتحفظ في السيرفر بس.',
                      'Hugging Face is not connected: versions are kept on the server only.',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed:
                          active || !enough || data['kaggle_ready'] != true
                          ? null
                          : () => _start('kaggle'),
                      icon: const Icon(Icons.model_training),
                      label: Text(
                        _t(context, 'درّب توا (مجاني)', 'Train now (free)'),
                      ),
                    ),
                    if (data['fal_training'] == true)
                      OutlinedButton.icon(
                        onPressed: active || !enough
                            ? null
                            : () => _start('fal', cost: trainingUsd),
                        icon: const Icon(Icons.payments_outlined),
                        label: Text(
                          _t(
                            context,
                            'درّب على fal (حوالي \$${trainingUsd.toStringAsFixed(2)})',
                            'Train on fal (about \$${trainingUsd.toStringAsFixed(2)})',
                          ),
                        ),
                      ),
                  ],
                ),
                if (!enough) ...[
                  const SizedBox(height: 6),
                  Text(
                    _t(
                      context,
                      'لازم ${data['minimum']} صورة موافق عليها على الأقل.',
                      'At least ${data['minimum']} approved pictures are needed.',
                    ),
                  ),
                ],
                for (final run in runs) ...[
                  const Divider(height: 24),
                  Text(
                    '${formatDateTime(run['created_at'] as String?)} · ${run['engine'] == 'fal' ? 'fal' : 'Kaggle'} · ${_runStatus('${run['status']}')}'
                    '${asInt(run['photos']) > 0 ? ' · ${_t(context, '${run['photos']} صورة', '${run['photos']} pictures')}' : ''}'
                    '${((run['cost_usd'] as num?) ?? 0) > 0 ? ' · ~\$${(run['cost_usd'] as num).toStringAsFixed(2)}' : ''}',
                  ),
                  if (run['error'] is String)
                    Text(
                      run['error'] as String,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (versions.isNotEmpty)
            SectionCard(
              title: _t(context, 'النسخ', 'Versions'),
              child: Column(
                children: [
                  for (final version in versions)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _t(
                          context,
                          'نسخة ${version['number']} · ${version['photos']} صورة',
                          'Version ${version['number']} · ${version['photos']} pictures',
                        ),
                      ),
                      subtitle: Text(_versionStatus('${version['status']}')),
                      trailing: version['status'] != 'candidate'
                          ? null
                          : asInt(version['pairs']) > 0
                          ? FilledButton(
                              onPressed: () => _compare(asInt(version['id'])),
                              child: Text(_t(context, 'قارن', 'Compare')),
                            )
                          : data['fal_ready'] == true && !active
                          ? OutlinedButton(
                              onPressed: () => _drawComparison(
                                asInt(version['id']),
                                compareUsd,
                              ),
                              child: Text(
                                _t(
                                  context,
                                  'ارسم المقارنة (~\$${compareUsd.toStringAsFixed(2)})',
                                  'Draw comparison (~\$${compareUsd.toStringAsFixed(2)})',
                                ),
                              ),
                            )
                          : Text(_t(context, 'بلا صور مقارنة', 'No pictures')),
                    ),
                ],
              ),
            ),
          NanoLiboSamples(api: widget.api, onChanged: _reload),
        ],
      );
    },
  );
}

/// Customers' pictures waiting for the owner, who approves or rejects the ones tapped, or all of them.
class NanoLiboSamples extends StatefulWidget {
  const NanoLiboSamples({
    super.key,
    required this.api,
    required this.onChanged,
  });
  final ConsoleApi api;
  final VoidCallback onChanged;

  @override
  State<NanoLiboSamples> createState() => _NanoLiboSamplesState();
}

class _NanoLiboSamplesState extends State<NanoLiboSamples> {
  late Future<PageResult> _page = widget.api.nanoLiboSamples();
  final _chosen = <int>{};
  bool _busy = false;

  Future<void> _review(bool approve) async {
    String? reason;
    if (!approve) {
      reason = await askText(
        context,
        title: _t(context, 'علاش نرفضوها؟', 'Why reject?'),
        label: _t(context, 'السبب', 'Reason'),
        action: _t(context, 'ارفض', 'Reject'),
      );
      if (reason == null || !mounted) return;
    }
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () => widget.api.reviewNanoLiboSamples(
        _chosen.toList(),
        approve: approve,
        reason: reason,
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => SectionCard(
    title: _t(
      context,
      'صور من الزباين الموافقين',
      'Pictures from customers who agreed',
    ),
    child: Loader<PageResult>(
      future: _page,
      onRetry: () => setState(() {
        _page = widget.api.nanoLiboSamples();
      }),
      builder: (context, page) {
        if (page.items.isEmpty) {
          return Text(
            _t(
              context,
              'ما فيش صور تستنى. تجي هني لما زبون يشغّل «ساعد ليبو يتعلّم من صوري».',
              'Nothing is waiting. Pictures appear when a customer turns on “Help Libo learn from my pictures”.',
            ),
          );
        }
        final ids = [for (final item in page.items) asInt(item['id'])];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _t(
                      context,
                      '${page.total} تستنى. اضغط على الصور اللي تبيها.',
                      '${page.total} waiting. Tap the ones you want.',
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(
                    () => _chosen.length == ids.length
                        ? _chosen.clear()
                        : _chosen.addAll(ids),
                  ),
                  child: Text(
                    _chosen.length == ids.length
                        ? _t(context, 'ولا وحدة', 'None')
                        : _t(context, 'اختار الكل', 'Select all'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in page.items)
                  _SampleTile(
                    key: ValueKey('sample-${item['id']}'),
                    url: widget.api.nanoLiboSampleUrl(asInt(item['id'])),
                    caption: '${item['caption']}',
                    chosen: _chosen.contains(asInt(item['id'])),
                    onTap: () => setState(() {
                      final id = asInt(item['id']);
                      if (!_chosen.remove(id)) _chosen.add(id);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy || _chosen.isEmpty
                      ? null
                      : () => _review(true),
                  child: Text(
                    _t(
                      context,
                      'وافق على ${_chosen.length}',
                      'Approve ${_chosen.length}',
                    ),
                  ),
                ),
                OutlinedButton(
                  onPressed: _busy || _chosen.isEmpty
                      ? null
                      : () => _review(false),
                  child: Text(
                    _t(
                      context,
                      'ارفض ${_chosen.length}',
                      'Reject ${_chosen.length}',
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

class _SampleTile extends StatelessWidget {
  const _SampleTile({
    super.key,
    required this.url,
    required this.caption,
    required this.chosen,
    required this.onTap,
  });
  final String url;
  final String caption;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: chosen,
      label: caption,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 150,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              width: 2,
              color: chosen ? scheme.primary : scheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: _Picture(url),
              ),
              const SizedBox(height: 4),
              Text(
                caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture(this.url);
  final String url;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const Icon(Icons.image_outlined),
    ),
  );
}

/// The 50 test prompts drawn by both versions. Which column is the new one is only told after the choice.
class NanoLiboComparePage extends StatefulWidget {
  const NanoLiboComparePage({super.key, required this.api, required this.id});
  final ConsoleApi api;
  final int id;

  @override
  State<NanoLiboComparePage> createState() => _NanoLiboComparePageState();
}

class _NanoLiboComparePageState extends State<NanoLiboComparePage> {
  late Future<Json> _data = widget.api.nanoLiboVersion(widget.id);
  bool _busy = false;

  Future<void> _choose(String side) async {
    final ok = await confirmAction(
      context,
      title: _t(context, 'متأكد من اختيارك؟', 'Sure about your choice?'),
      body: _t(
        context,
        'لو اخترت النسخة الجديدة، ليبو يرسم بيها من توا. غير هكي يقعد على القديمة.',
        'If you picked the new version, Libo draws with it from now on. Otherwise it stays on the old one.',
      ),
      action: _t(context, 'أكّد', 'Confirm'),
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final approved = await widget.api.chooseNanoLiboVersion(widget.id, side);
      if (!mounted) return;
      showNotice(
        context,
        approved
            ? _t(
                context,
                'اخترت الجديدة، وليبو يرسم بيها من توا.',
                'You picked the new version. Libo uses it now.',
              )
            : _t(
                context,
                'الجديدة ما طلعتش أحسن، وقعدنا على القديمة.',
                'The new version was not better. The old one stays.',
              ),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showNotice(context, failureText(context, error), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_t(context, 'أنهي أحسن؟', 'Which is better?'))),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: _busy ? null : () => _choose('a'),
              child: Text(_t(context, '«أ» أحسن', 'A is better')),
            ),
            FilledButton(
              onPressed: _busy ? null : () => _choose('b'),
              child: Text(_t(context, '«ب» أحسن', 'B is better')),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _choose('none'),
              child: Text(_t(context, 'ما فيش فرق', 'No difference')),
            ),
          ],
        ),
      ),
    ),
    body: Loader<Json>(
      future: _data,
      onRetry: () => setState(() {
        _data = widget.api.nanoLiboVersion(widget.id);
      }),
      builder: (context, data) {
        final prompts = (data['prompts'] as List).cast<String>();
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: prompts.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _t(
                    context,
                    'نفس الطلب مرسوم بنسختين. وحدة جديدة ووحدة قديمة، وما نقولولكش أنهي لين تختار.',
                    'The same prompt drawn by two versions, one new and one old. We tell you which after you choose.',
                  ),
                ),
              );
            }
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '$index. ${prompts[index - 1]}',
                        textDirection: TextDirection.ltr,
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          for (final (side, label) in [
                            ('a', _t(context, 'أ', 'A')),
                            ('b', _t(context, 'ب', 'B')),
                          ])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                child: Column(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: _Picture(
                                        widget.api.nanoLiboVersionUrl(
                                          widget.id,
                                          index - 1,
                                          side,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      label,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}
