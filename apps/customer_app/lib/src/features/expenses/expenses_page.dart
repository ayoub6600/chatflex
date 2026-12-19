import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../study/study_common.dart' show tr;

/// «مصاريفي»: snap a receipt and it is saved in dinars; the month shows where
/// the money went, the monthly budget, and how much is left for each day.
class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key, required this.api, this.pickPhoto});

  final ChatFlexApiClient api;

  /// Tests hand in a photo instead of opening the camera.
  final Future<Uint8List?> Function(bool camera)? pickPhoto;

  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

const _categories = <String, (IconData, Color, String, String)>{
  'food': (
    Icons.shopping_basket_rounded,
    Color(0xFF16A34A),
    'سوق وأكل',
    'Groceries',
  ),
  'restaurant': (
    Icons.restaurant_rounded,
    Color(0xFFF97316),
    'مطاعم وقهاوي',
    'Eating out',
  ),
  'transport': (
    Icons.local_gas_station_rounded,
    Color(0xFF0EA5E9),
    'بنزين ومواصلات',
    'Transport',
  ),
  'bills': (
    Icons.receipt_long_rounded,
    Color(0xFF6366F1),
    'فواتير ورصيد',
    'Bills',
  ),
  'health': (
    Icons.medical_services_rounded,
    Color(0xFFEF4444),
    'صحة ودوا',
    'Health',
  ),
  'home': (Icons.chair_rounded, Color(0xFF8B5CF6), 'حوايج البيت', 'Home'),
  'clothes': (Icons.checkroom_rounded, Color(0xFFEC4899), 'لبس', 'Clothes'),
  'education': (Icons.school_rounded, Color(0xFF3B82F6), 'قراية', 'Education'),
  'fun': (Icons.celebration_rounded, Color(0xFFEAB308), 'طلعات وترفيه', 'Fun'),
  'other': (
    Icons.more_horiz_rounded,
    Color(0xFF64748B),
    'حاجات ثانية',
    'Other',
  ),
};

/// 37500 → "37.5", 250000 → "250".
String dinars(int milli) {
  final sign = milli < 0 ? '-' : '';
  final abs = milli.abs();
  final fraction = (abs % 1000)
      .toString()
      .padLeft(3, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return '$sign${abs ~/ 1000}${fraction.isEmpty ? '' : '.$fraction'}';
}

class _ExpensesPageState extends State<ExpensesPage> {
  Map<String, dynamic>? _month;
  String? _monthKey;
  bool _failed = false;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final month = await widget.api.expenses(month: _monthKey);
      if (!mounted) return;
      setState(() {
        _month = month;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _shiftMonth(int by) {
    final key = (_month?['month'] as String?) ?? '';
    final parts = key.split('-');
    if (parts.length != 2) return;
    final date = DateTime(int.parse(parts[0]), int.parse(parts[1]) + by);
    setState(() {
      _monthKey = '${date.year}-${date.month.toString().padLeft(2, '0')}';
      _month = null;
    });
    _load();
  }

  Future<Uint8List?> _pick(bool camera) async {
    if (widget.pickPhoto != null) return widget.pickPhoto!(camera);
    final file = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1800,
      maxHeight: 1800,
      imageQuality: 85,
    );
    return file?.readAsBytes();
  }

  Future<void> _snapReceipt(bool camera) async {
    Uint8List? photo;
    try {
      photo = await _pick(camera);
    } catch (_) {
      _snack(
        tr(context, 'ما قدرناش نفتح الكاميرا.', "Couldn't open the camera."),
      );
      return;
    }
    if (photo == null || !mounted) return;
    setState(() => _reading = true);
    try {
      final saved = await widget.api.addReceipt(photo);
      if (!mounted) return;
      _monthKey = null;
      await _load();
      if (!mounted) return;
      setState(() => _reading = false);
      await _edit(saved, justRead: true);
    } on DioException catch (error) {
      final message = (error.response?.data is Map)
          ? (error.response!.data as Map)['message']
          : null;
      _snack(
        message is String
            ? message
            : tr(
                context,
                'ما قدرناش نقرا الفاتورة. جرّب مرة ثانية.',
                "Couldn't read the receipt. Try again.",
              ),
      );
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _edit(
    Map<String, dynamic>? expense, {
    bool justRead = false,
  }) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => GlassSheet(
        child: _ExpenseSheet(
          api: widget.api,
          expense: expense,
          justRead: justRead,
        ),
      ),
    );
    if (changed == true) _load();
  }

  Future<void> _setBudget() async {
    final month = _month;
    final current = month?['budget_milli'] as int?;
    final suggested = month?['suggested_budget_milli'] as int?;
    final controller = TextEditingController(
      text: current != null
          ? dinars(current)
          : (suggested != null ? dinars(suggested) : ''),
    );
    final typed = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'ميزانية الشهر', 'Monthly budget')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (suggested != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  tr(
                    context,
                    'حسب الشهور اللي فاتت، تصرف تقريبا ${dinars(suggested)} د.ل في الشهر.',
                    'From past months you spend about ${dinars(suggested)} LYD a month.',
                  ),
                ),
              ),
            TextField(
              key: const ValueKey('expenses-budget-field'),
              controller: controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                suffixText: tr(context, 'د.ل', 'LYD'),
              ),
            ),
          ],
        ),
        actions: [
          if (current != null)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: Text(tr(context, 'شيل الميزانية', 'Remove')),
            ),
          FilledButton(
            key: const ValueKey('expenses-budget-save'),
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(tr(context, 'احفظ', 'Save')),
          ),
        ],
      ),
    );
    if (typed == null) return;
    try {
      final month = await widget.api.setExpenseBudget(typed);
      if (mounted) {
        setState(() {
          _month = month;
          _monthKey = null;
        });
      }
    } on DioException {
      _snack(
        tr(
          context,
          'اكتب المبلغ بالأرقام، مثلا 1500.',
          'Type the amount in numbers, e.g. 1500.',
        ),
      );
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final month = _month;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'مصاريفي', 'My spending')),
        actions: [
          IconButton(
            key: const ValueKey('expenses-add-manual'),
            tooltip: tr(context, 'زيد بإيدك', 'Add by hand'),
            icon: const Icon(Icons.edit_note_rounded),
            onPressed: () => _edit(null),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('expenses-snap'),
        backgroundColor: ChatFlexColors.orange,
        foregroundColor: Colors.white,
        onPressed: _reading ? null : () => _chooseSource(),
        icon: _reading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.document_scanner_rounded),
        label: Text(
          _reading
              ? tr(context, 'نقرا في الفاتورة…', 'Reading receipt…')
              : tr(context, 'صوّر فاتورة', 'Snap a receipt'),
        ),
      ),
      body: RefreshIndicator(
        color: ChatFlexColors.orange,
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('expenses-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
          children: [
            if (month == null && !_failed)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (month == null)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  tr(
                    context,
                    'ما قدرناش نجيبو مصاريفك. اسحب لتحت باش تعاود.',
                    "Couldn't load. Pull down to retry.",
                  ),
                  textAlign: TextAlign.center,
                ),
              )
            else ...[
              _monthBar(context, month),
              const SizedBox(height: 8),
              _BudgetCard(month: month, onBudget: _setBudget),
              const SizedBox(height: 12),
              if ((month['categories'] as List).isNotEmpty) ...[
                _CategoriesCard(
                  categories: (month['categories'] as List).cast<Map>(),
                ),
                const SizedBox(height: 16),
              ],
              if ((month['expenses'] as List).isEmpty)
                _empty(context)
              else
                for (final e
                    in (month['expenses'] as List).cast<Map<String, dynamic>>())
                  _expenseTile(context, e),
            ],
          ],
        ),
      ),
    );
  }

  void _chooseSource() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('expenses-camera'),
              leading: const Icon(Icons.photo_camera_rounded),
              title: Text(tr(context, 'صوّر الفاتورة توا', 'Take a photo')),
              onTap: () {
                Navigator.pop(sheet);
                _snapReceipt(true);
              },
            ),
            ListTile(
              key: const ValueKey('expenses-gallery'),
              leading: const Icon(Icons.photo_library_rounded),
              title: Text(tr(context, 'من الصور', 'From gallery')),
              onTap: () {
                Navigator.pop(sheet);
                _snapReceipt(false);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _monthBar(BuildContext context, Map<String, dynamic> month) {
    final parts = '${month['month']}'.split('-');
    final names = tr(
      context,
      'يناير,فبراير,مارس,أبريل,مايو,يونيو,يوليو,أغسطس,سبتمبر,أكتوبر,نوفمبر,ديسمبر',
      'January,February,March,April,May,June,July,August,September,October,November,December',
    ).split(',');
    final label = parts.length == 2
        ? '${names[int.parse(parts[1]) - 1]} ${parts[0]}'
        : '';
    return Row(
      children: [
        IconButton(
          key: const ValueKey('expenses-prev-month'),
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: () => _shiftMonth(-1),
        ),
        Expanded(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
        ),
        IconButton(
          key: const ValueKey('expenses-next-month'),
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: month['is_current'] == true ? null : () => _shiftMonth(1),
        ),
      ],
    );
  }

  Widget _empty(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
    child: Column(
      children: [
        const Icon(
          Icons.receipt_long_rounded,
          size: 56,
          color: ChatFlexColors.orange,
        ),
        const SizedBox(height: 12),
        Text(
          tr(
            context,
            'صوّر أي فاتورة (سوق، بنزين، صيدلية، مطعم) ونحسبهالك بالدينار ونرتبها وحدنا.',
            'Snap any receipt and we add it up in dinars and sort it for you.',
          ),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );

  Widget _expenseTile(BuildContext context, Map<String, dynamic> e) {
    final cat = _categories[e['category']] ?? _categories['other']!;
    final title = (e['merchant'] as String?)?.isNotEmpty == true
        ? e['merchant'] as String
        : tr(context, cat.$3, cat.$4);
    final original = e['original_currency'] != null
        ? ' · ${dinars(e['original_milli'] as int)} ${e['original_currency']}'
        : '';
    return Card(
      key: ValueKey('expense-${e['id']}'),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => _edit(e),
        leading: CircleAvatar(
          backgroundColor: cat.$2.withValues(alpha: 0.15),
          child: Icon(cat.$1, color: cat.$2, size: 22),
        ),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('${e['spent_on']}$original'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (e['source'] == 'receipt')
              const Padding(
                padding: EdgeInsetsDirectional.only(end: 6),
                child: Icon(
                  Icons.document_scanner_outlined,
                  size: 16,
                  color: Colors.grey,
                ),
              ),
            Text(
              '${dinars(e['amount_milli'] as int)} ${tr(context, 'د.ل', 'LYD')}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// Spent against the budget: a ring, what's left, and what's left per day.
class _BudgetCard extends StatelessWidget {
  const _BudgetCard({required this.month, required this.onBudget});

  final Map<String, dynamic> month;
  final VoidCallback onBudget;

  @override
  Widget build(BuildContext context) {
    final total = month['total_milli'] as int;
    final budget = month['budget_milli'] as int?;
    final status = month['status'] as String;
    final color = switch (status) {
      'over' => const Color(0xFFEF4444),
      'watch' => const Color(0xFFF59E0B),
      _ => const Color(0xFF16A34A),
    };
    final share = budget == null || budget == 0
        ? 0.0
        : (total / budget).clamp(0.0, 1.0);
    final lyd = tr(context, 'د.ل', 'LYD');
    final perDay = month['per_day_left_milli'] as int?;
    final projected = month['projected_milli'] as int?;
    final previous = month['previous_total_milli'] as int? ?? 0;
    final lines = <String>[
      if (budget != null && status == 'over')
        tr(
          context,
          'عديت الميزانية بـ ${dinars(total - budget)} $lyd. خفّف شوية لين آخر الشهر.',
          'Over budget by ${dinars(total - budget)} $lyd.',
        )
      else if (budget != null)
        tr(
          context,
          'باقيلك ${dinars(budget - total)} $lyd من ${dinars(budget)}.',
          '${dinars(budget - total)} of ${dinars(budget)} $lyd left.',
        ),
      if (perDay != null)
        tr(
          context,
          'تقدر تصرف ${dinars(perDay)} $lyd في اليوم لين آخر الشهر.',
          'You can spend ${dinars(perDay)} $lyd a day until month end.',
        ),
      if (status == 'watch' && projected != null)
        tr(
          context,
          'على هالحال بتوصل ${dinars(projected)} $lyd آخر الشهر.',
          'At this pace: ${dinars(projected)} $lyd by month end.',
        ),
      if (budget == null && month['suggested_budget_milli'] != null)
        tr(
          context,
          'نقترحلك ميزانية ${dinars(month['suggested_budget_milli'] as int)} $lyd حسب الشهور اللي فاتت.',
          'Suggested budget: ${dinars(month['suggested_budget_milli'] as int)} $lyd.',
        ),
      if (previous > 0)
        tr(
          context,
          'الشهر اللي فات: ${dinars(previous)} $lyd.',
          'Last month: ${dinars(previous)} $lyd.',
        ),
    ];
    return GlassPanel(
      key: const ValueKey('expenses-budget-card'),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            height: 92,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: budget == null ? 0 : share),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (_, value, _) => CircularProgressIndicator(
                      value: budget == null ? 0 : value,
                      strokeWidth: 9,
                      strokeCap: StrokeCap.round,
                      backgroundColor: color.withValues(alpha: 0.15),
                      color: color,
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      child: Text(
                        dinars(total),
                        key: const ValueKey('expenses-total'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                        ),
                      ),
                    ),
                    Text(lyd, style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, 'صرفت هالشهر', 'Spent this month'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                for (final line in lines)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(line, style: const TextStyle(fontSize: 13)),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('expenses-set-budget'),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: ChatFlexColors.orange,
                    ),
                    onPressed: onBudget,
                    icon: const Icon(Icons.savings_outlined, size: 18),
                    label: Text(
                      budget == null
                          ? tr(context, 'حط ميزانية للشهر', 'Set a budget')
                          : tr(context, 'غيّر الميزانية', 'Change budget'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the money went: one bar per category, biggest first.
class _CategoriesCard extends StatelessWidget {
  const _CategoriesCard({required this.categories});

  final List<Map> categories;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, 'وين مشت فلوسك', 'Where it went'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          for (final c in categories) ...[
            Builder(
              builder: (context) {
                final cat = _categories[c['code']] ?? _categories['other']!;
                return Row(
                  children: [
                    Icon(cat.$1, color: cat.$2, size: 18),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 104,
                      child: Text(
                        tr(context, cat.$3, cat.$4),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(
                            begin: 0,
                            end: (c['percent'] as int) / 100,
                          ),
                          duration: const Duration(milliseconds: 600),
                          builder: (_, v, _) => LinearProgressIndicator(
                            value: v,
                            minHeight: 8,
                            color: cat.$2,
                            backgroundColor: cat.$2.withValues(alpha: 0.12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 64,
                      child: Text(
                        dinars(c['total_milli'] as int),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

/// Add an expense by hand, or check and fix one (right after a receipt is read).
class _ExpenseSheet extends StatefulWidget {
  const _ExpenseSheet({required this.api, this.expense, this.justRead = false});

  final ChatFlexApiClient api;
  final Map<String, dynamic>? expense;
  final bool justRead;

  @override
  State<_ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends State<_ExpenseSheet> {
  late final TextEditingController _amount;
  late final TextEditingController _merchant;
  late String _category;
  late DateTime _date;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.expense;
    _amount = TextEditingController(
      text: e == null ? '' : dinars(e['amount_milli'] as int),
    );
    _merchant = TextEditingController(text: (e?['merchant'] as String?) ?? '');
    _category = (e?['category'] as String?) ?? 'food';
    _date = DateTime.tryParse('${e?['spent_on']}') ?? DateTime.now();
  }

  @override
  void dispose() {
    _amount.dispose();
    _merchant.dispose();
    super.dispose();
  }

  String get _dateText =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.api.saveExpense(
        id: widget.expense?['id'] as int?,
        amount: _amount.text.trim(),
        category: _category,
        merchant: _merchant.text.trim(),
        spentOn: _dateText,
      );
      if (mounted) Navigator.pop(context, true);
    } on DioException {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              context,
              'اكتب المبلغ بالأرقام، مثلا 12.5',
              'Type the amount in numbers, e.g. 12.5',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _delete() async {
    setState(() => _saving = true);
    try {
      await widget.api.deleteExpense(widget.expense!['id'] as int);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.expense;
    final items = ((e?['items'] as List?) ?? const []).cast<Map>();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.justRead
                  ? tr(
                      context,
                      'قريناها ✅ شيّك وصلّح لو فيه غلط',
                      'Read ✅ check and fix if needed',
                    )
                  : (e == null
                        ? tr(context, 'زيد مصروف', 'Add expense')
                        : tr(context, 'المصروف', 'Expense')),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('expense-amount'),
              controller: _amount,
              autofocus: e == null,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: tr(context, 'المبلغ', 'Amount'),
                suffixText: tr(context, 'د.ل', 'LYD'),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('expense-merchant'),
              controller: _merchant,
              decoration: InputDecoration(
                labelText: tr(context, 'المحل (اختياري)', 'Shop (optional)'),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in _categories.entries)
                  ChoiceChip(
                    key: ValueKey('expense-cat-${entry.key}'),
                    avatar: Icon(
                      entry.value.$1,
                      size: 16,
                      color: entry.value.$2,
                    ),
                    label: Text(tr(context, entry.value.$3, entry.value.$4)),
                    selected: _category == entry.key,
                    onSelected: (_) => setState(() => _category = entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_rounded),
              title: Text(_dateText),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2021),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _date = picked);
              },
            ),
            if (items.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  tr(
                    context,
                    'الأصناف (${items.length})',
                    'Items (${items.length})',
                  ),
                ),
                children: [
                  for (final item in items)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${item['name']}'),
                      trailing: item['price_milli'] == null
                          ? null
                          : Text(dinars(item['price_milli'] as int)),
                    ),
                ],
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (e != null)
                  TextButton.icon(
                    key: const ValueKey('expense-delete'),
                    style: TextButton.styleFrom(foregroundColor: Colors.red),
                    onPressed: _saving ? null : _delete,
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: Text(tr(context, 'امسح', 'Delete')),
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('expense-save'),
                  style: FilledButton.styleFrom(
                    backgroundColor: ChatFlexColors.orange,
                  ),
                  onPressed: _saving ? null : _save,
                  child: Text(tr(context, 'احفظ', 'Save')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
