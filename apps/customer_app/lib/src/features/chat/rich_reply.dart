import 'dart:convert';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// A reply that shows more than text: Markdown tables as real tables and
/// ```chart blocks as live charts (they grow in, a tap shows the numbers,
/// and the kind can be switched between bars, a line and a pie).
/// Also light Markdown: **bold**, `#` headings and `-` bullets.
class RichReply extends StatelessWidget {
  const RichReply(this.text, {super.key, this.style, this.open});

  final String text;
  final TextStyle? style;

  /// Replaced in tests; opens links in the in-app browser by default.
  final void Function(Uri url)? open;

  static final _fence = RegExp(r'^\s*```\s*chart\s*$', caseSensitive: false);
  static final _tableLine = RegExp(r'^\s*\|.*\|\s*$');
  static final _divider = RegExp(r'^\s*\|?[\s:\-|]+\|?\s*$');
  static final _heading = RegExp(r'^\s*#{1,4}\s+(.+)$');
  static final _bullet = RegExp(r'^(\s*)[-*]\s+');

  /// Whether [text] has anything this widget draws differently from plain
  /// text; plain replies keep the simple text view.
  static bool hasRich(String text) =>
      text.contains('**') ||
      text.contains('```') ||
      RegExp(r'^\s*#{1,4}\s', multiLine: true).hasMatch(text) ||
      RegExp(r'^\s*\|.*\|\s*$', multiLine: true).hasMatch(text);

  /// The reply as words, for copying, reading aloud and sharing: tables as
  /// lines, charts as their numbers, no Markdown marks.
  static String plain(String text) {
    final out = <String>[];
    for (final block in parse(text)) {
      switch (block) {
        case TextBlock(:final text):
          out.add(
            text
                .replaceAll('**', '')
                .replaceAllMapped(_heading, (m) => m.group(1)!),
          );
        case TableBlock(:final header, :final rows):
          out.add(
            [
              header.join(' | '),
              for (final row in rows) row.join(' | '),
            ].join('\n'),
          );
        case ChartBlock(:final chart):
          out.add(chart.describe());
        case PendingChartBlock():
          break;
      }
    }
    return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  /// Splits a reply into text, tables and charts. A chart still being
  /// written (no closing fence yet) is a [PendingChartBlock].
  static List<ReplyBlock> parse(String text) {
    final blocks = <ReplyBlock>[];
    final lines = text.split('\n');
    final buffer = <String>[];
    void flush() {
      if (buffer.isEmpty) return;
      final joined = buffer.join('\n');
      if (joined.trim().isNotEmpty) blocks.add(TextBlock(joined.trimRight()));
      buffer.clear();
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_fence.hasMatch(line)) {
        flush();
        final json = StringBuffer();
        var closed = false;
        for (i++; i < lines.length; i++) {
          if (lines[i].trim() == '```') {
            closed = true;
            break;
          }
          json.writeln(lines[i]);
        }
        final chart = closed ? ChartSpec.tryParse(json.toString()) : null;
        if (chart != null) {
          blocks.add(ChartBlock(chart));
        } else if (!closed) {
          blocks.add(const PendingChartBlock());
        }
        continue;
      }
      if (_tableLine.hasMatch(line)) {
        final rows = <String>[];
        while (i < lines.length && _tableLine.hasMatch(lines[i])) {
          rows.add(lines[i]);
          i++;
        }
        i--;
        final cells = [
          for (final row in rows)
            if (!_divider.hasMatch(row)) _cells(row),
        ];
        if (cells.length >= 2 || (cells.isNotEmpty && rows.length >= 2)) {
          flush();
          final width = cells.map((r) => r.length).reduce(math.max);
          List<String> pad(List<String> r) => [
            ...r,
            for (var k = r.length; k < width; k++) '',
          ];
          blocks.add(
            TableBlock(pad(cells.first), [
              for (final r in cells.skip(1)) pad(r),
            ]),
          );
        } else {
          buffer.addAll(rows);
        }
        continue;
      }
      buffer.add(line);
    }
    flush();
    return blocks;
  }

  static List<String> _cells(String row) {
    var inner = row.trim();
    if (inner.startsWith('|')) inner = inner.substring(1);
    if (inner.endsWith('|')) inner = inner.substring(0, inner.length - 1);
    return [for (final cell in inner.split('|')) cell.trim()];
  }

  @override
  Widget build(BuildContext context) {
    final base = style ?? const TextStyle(height: 1.55);
    final blocks = parse(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, block) in blocks.indexed)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
            child: switch (block) {
              TextBlock(:final text) => _RichText(
                text,
                style: base,
                open: open,
              ),
              TableBlock() => ReplyTable(block: block),
              ChartBlock(:final chart) => LiveChart(chart: chart),
              PendingChartBlock() => const _ChartPlaceholder(),
            },
          ),
      ],
    );
  }
}

sealed class ReplyBlock {
  const ReplyBlock();
}

class TextBlock extends ReplyBlock {
  const TextBlock(this.text);
  final String text;
}

class TableBlock extends ReplyBlock {
  const TableBlock(this.header, this.rows);
  final List<String> header;
  final List<List<String>> rows;
}

class ChartBlock extends ReplyBlock {
  const ChartBlock(this.chart);
  final ChartSpec chart;
}

class PendingChartBlock extends ReplyBlock {
  const PendingChartBlock();
}

enum ChartKind { bar, line, pie }

class ChartSeries {
  const ChartSeries(this.name, this.values);
  final String name;
  final List<double> values;
}

/// What the model asked to draw: `{"type","title","unit","labels","series"}`.
class ChartSpec {
  const ChartSpec({
    required this.kind,
    required this.labels,
    required this.series,
    this.title = '',
    this.unit = '',
  });

  final ChartKind kind;
  final String title;
  final String unit;
  final List<String> labels;
  final List<ChartSeries> series;

  static const maxLabels = 12;
  static const maxSeries = 3;

  static ChartSpec? tryParse(String source) {
    try {
      final json = jsonDecode(source.trim());
      if (json is! Map) return null;
      final labels = [
        for (final label in (json['labels'] as List? ?? const []).take(
          maxLabels,
        ))
          '$label',
      ];
      final series = <ChartSeries>[];
      for (final item in (json['series'] as List? ?? const []).take(
        maxSeries,
      )) {
        if (item is! Map) continue;
        final values = [
          for (final value in (item['values'] as List? ?? const []).take(
            labels.length,
          ))
            value is num ? value.toDouble() : double.tryParse('$value') ?? 0,
        ];
        while (values.length < labels.length) {
          values.add(0);
        }
        series.add(ChartSeries('${item['name'] ?? ''}', values));
      }
      if (labels.isEmpty || series.isEmpty) return null;
      return ChartSpec(
        kind: ChartKind.values.asNameMap()['${json['type']}'] ?? ChartKind.bar,
        title: '${json['title'] ?? ''}'.trim(),
        unit: '${json['unit'] ?? ''}'.trim(),
        labels: labels,
        series: series,
      );
    } on FormatException {
      return null;
    }
  }

  String format(double value) {
    final rounded = value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(value.abs() < 10 ? 2 : 1);
    return unit.isEmpty ? rounded : '$rounded $unit';
  }

  /// The chart in words (copy, read aloud, share).
  String describe() {
    final lines = <String>[if (title.isNotEmpty) '📊 $title'];
    for (var i = 0; i < labels.length; i++) {
      final values = [
        for (final s in series)
          series.length > 1
              ? '${s.name}: ${format(s.values[i])}'
              : format(s.values[i]),
      ];
      lines.add('${labels[i]}: ${values.join('، ')}');
    }
    return lines.join('\n');
  }
}

/// Text with **bold**, headings, bullets and tappable links.
class _RichText extends StatefulWidget {
  const _RichText(this.text, {required this.style, this.open});

  final String text;
  final TextStyle style;
  final void Function(Uri url)? open;

  @override
  State<_RichText> createState() => _RichTextState();
}

class _RichTextState extends State<_RichText> {
  final _taps = <TapGestureRecognizer>[];

  static final _inline = RegExp(
    r'\*\*(.+?)\*\*|\[([^\]\n]{1,120})\]\((https://[^\s)]+)\)|https://[^\s)\]]+',
  );

  @override
  void dispose() {
    for (final tap in _taps) {
      tap.dispose();
    }
    super.dispose();
  }

  void _openUrl(Uri url) {
    final open = widget.open;
    if (open != null) {
      open(url);
    } else {
      launchUrl(url, mode: LaunchMode.inAppBrowserView);
    }
  }

  List<InlineSpan> _spans(String line, {bool bold = false}) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final match in _inline.allMatches(line)) {
      if (match.start > last) {
        spans.add(TextSpan(text: line.substring(last, match.start)));
      }
      if (match.group(1) != null) {
        spans.add(
          TextSpan(
            children: _spans(match.group(1)!, bold: true),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        );
      } else {
        final link = match.group(3) ?? match.group(0)!;
        final url = Uri.tryParse(link);
        if (url == null) {
          spans.add(TextSpan(text: match.group(0)));
        } else {
          final tap = TapGestureRecognizer()..onTap = () => _openUrl(url);
          _taps.add(tap);
          spans.add(
            TextSpan(
              text: match.group(2) ?? link,
              recognizer: tap,
              style: const TextStyle(
                color: ChatFlexColors.orange,
                decoration: TextDecoration.underline,
                decorationColor: ChatFlexColors.orange,
              ),
            ),
          );
        }
      }
      last = match.end;
    }
    if (last < line.length) spans.add(TextSpan(text: line.substring(last)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
    final spans = <InlineSpan>[];
    final lines = widget.text.split('\n');
    for (final (index, raw) in lines.indexed) {
      if (index > 0) spans.add(const TextSpan(text: '\n'));
      final heading = RichReply._heading.firstMatch(raw);
      if (heading != null) {
        spans.add(
          TextSpan(
            children: _spans(heading.group(1)!.replaceAll('**', '')),
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16.5,
              color: ChatFlexColors.orange,
            ),
          ),
        );
        continue;
      }
      final line = raw.replaceFirstMapped(
        RichReply._bullet,
        (m) => '${m.group(1)}•  ',
      );
      spans.addAll(_spans(line));
    }
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }
}

/// A Markdown table as a real table: header in color, striped rows, scrolls
/// sideways when wide, grows in when it appears. Long-press copies it.
class ReplyTable extends StatelessWidget {
  const ReplyTable({super.key, required this.block});

  final TableBlock block;

  static final _number = RegExp(r'^[\s\d.,٫٬%+\-−$€£]+(\s?\S{0,5})?$');

  void _copy(BuildContext context) {
    Clipboard.setData(
      ClipboardData(
        text: [
          block.header.join('\t'),
          for (final row in block.rows) row.join('\t'),
        ].join('\n'),
      ),
    );
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.tableCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final line = scheme.onSurface.withValues(alpha: .10);
    Widget cell(String text, {bool header = false, bool alt = false}) {
      final numeric = !header && _number.hasMatch(text) && text.isNotEmpty;
      return Container(
        constraints: const BoxConstraints(minWidth: 64, maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Text.rich(
          TextSpan(text: text.replaceAll('**', '')),
          textDirection: numeric ? TextDirection.ltr : null,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.35,
            fontWeight: header ? FontWeight.w800 : FontWeight.w500,
            color: header ? ChatFlexColors.orange : null,
            fontFeatures: numeric ? const [FontFeature.tabularFigures()] : null,
          ),
        ),
      );
    }

    final table = Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      border: TableBorder(horizontalInside: BorderSide(color: line)),
      children: [
        TableRow(
          decoration: BoxDecoration(
            color: ChatFlexColors.orange.withValues(alpha: .12),
          ),
          children: [for (final h in block.header) cell(h, header: true)],
        ),
        for (final (i, row) in block.rows.indexed)
          TableRow(
            decoration: BoxDecoration(
              color: i.isOdd
                  ? scheme.onSurface.withValues(alpha: .035)
                  : Colors.transparent,
            ),
            children: [for (final c in row) cell(c, alt: i.isOdd)],
          ),
      ],
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - t)),
          child: child,
        ),
      ),
      child: GestureDetector(
        key: const ValueKey('reply-table'),
        onLongPress: () => _copy(context),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: line),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: table,
          ),
        ),
      ),
    );
  }
}

class _ChartPlaceholder extends StatelessWidget {
  const _ChartPlaceholder();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('chart-pending'),
      height: 120,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: scheme.onSurface.withValues(alpha: .04),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.bar_chart_rounded, color: ChatFlexColors.orange),
          const SizedBox(width: 8),
          Text(
            context.l10n.chartDrawing,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// A chart in a reply: it grows in, a tap on a bar, point or slice shows its
/// numbers, and the chips switch between bars, a line and a pie.
class LiveChart extends StatefulWidget {
  const LiveChart({super.key, required this.chart});

  final ChartSpec chart;

  /// Validated categorical slots (blue, orange, aqua, then the rest for pie
  /// slices), light and dark.
  static const light = [
    Color(0xFF257DE0),
    Color(0xFFF47230),
    Color(0xFF00B894),
    Color(0xFFF2A600),
    Color(0xFFEE7FAC),
    Color(0xFF008A17),
    Color(0xFF6A4CE2),
    Color(0xFFEC4647),
  ];
  static const dark = [
    Color(0xFF338CED),
    Color(0xFFE76624),
    Color(0xFF00A888),
    Color(0xFFD28E05),
    Color(0xFFE24D8B),
    Color(0xFF0AAC23),
    Color(0xFF9887EF),
    Color(0xFFEB6263),
  ];

  @override
  State<LiveChart> createState() => _LiveChartState();
}

class _LiveChartState extends State<LiveChart>
    with SingleTickerProviderStateMixin {
  late ChartKind _kind = widget.chart.kind;
  int? _selected;
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward();

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  void _switch(ChartKind kind) {
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      _selected = null;
    });
    _grow.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final chart = widget.chart;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.brightness == Brightness.dark
        ? LiveChart.dark
        : LiveChart.light;
    final l10n = context.l10n;
    final pieSlices = chart.labels.length <= colors.length;
    final selected = _selected;
    return Container(
      key: const ValueKey('live-chart'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.onSurface.withValues(alpha: .10)),
        color: scheme.surface.withValues(alpha: .35),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  chart.title.isEmpty ? '📊' : chart.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                  ),
                ),
              ),
              for (final kind in [
                ChartKind.bar,
                ChartKind.line,
                if (pieSlices) ChartKind.pie,
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4),
                  child: _KindChip(
                    key: ValueKey('chart-kind-${kind.name}'),
                    icon: switch (kind) {
                      ChartKind.bar => Icons.bar_chart_rounded,
                      ChartKind.line => Icons.show_chart_rounded,
                      ChartKind.pie => Icons.pie_chart_rounded,
                    },
                    tooltip: switch (kind) {
                      ChartKind.bar => l10n.chartBar,
                      ChartKind.line => l10n.chartLine,
                      ChartKind.pie => l10n.chartPie,
                    },
                    selected: kind == _kind,
                    onTap: () => _switch(kind),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(
                constraints.maxWidth,
                _kind == ChartKind.pie ? 190 : 200,
              );
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) {
                  final hit = _ChartPainter.labelAt(
                    chart,
                    _kind,
                    size,
                    details.localPosition,
                  );
                  setState(() => _selected = hit == _selected ? null : hit);
                },
                child: AnimatedBuilder(
                  animation: _grow,
                  builder: (context, _) => CustomPaint(
                    size: size,
                    painter: _ChartPainter(
                      chart: chart,
                      kind: _kind,
                      progress: Curves.easeOutCubic.transform(_grow.value),
                      colors: colors,
                      ink: scheme.onSurfaceVariant,
                      grid: scheme.onSurface.withValues(alpha: .08),
                      surface: scheme.surfaceContainer,
                      selected: selected,
                      font: theme.textTheme.bodyMedium?.fontFamily,
                    ),
                  ),
                ),
              );
            },
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: selected == null
                ? const SizedBox(width: double.infinity)
                : Container(
                    key: const ValueKey('chart-tip'),
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.onSurface.withValues(alpha: .06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _tip(chart, selected),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
          ),
          if (chart.series.length > 1 || _kind == ChartKind.pie)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (_kind == ChartKind.pie)
                    for (final (i, label) in chart.labels.indexed)
                      _Legend(colors[i % colors.length], label)
                  else
                    for (final (i, s) in chart.series.indexed)
                      _Legend(colors[i], s.name),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _tip(ChartSpec chart, int index) {
    final label = chart.labels[index];
    if (_kind == ChartKind.pie) {
      final values = chart.series.first.values;
      final total = values.fold<double>(0, (a, b) => a + b.abs());
      final share = total == 0 ? 0 : values[index].abs() / total * 100;
      return '$label: ${chart.format(values[index])} (${share.toStringAsFixed(0)}%)';
    }
    final values = [
      for (final s in chart.series)
        chart.series.length > 1
            ? '${s.name} ${chart.format(s.values[index])}'
            : chart.format(s.values[index]),
    ];
    return '$label: ${values.join('  ·  ')}';
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: selected
                ? ChatFlexColors.orange.withValues(alpha: .16)
                : Colors.transparent,
          ),
          child: Icon(
            icon,
            size: 18,
            color: selected ? ChatFlexColors.orange : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.color, this.label);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.chart,
    required this.kind,
    required this.progress,
    required this.colors,
    required this.ink,
    required this.grid,
    required this.surface,
    required this.selected,
    this.font,
  });

  /// The app's font, so labels on the chart match the text around it.
  final String? font;
  final ChartSpec chart;
  final ChartKind kind;
  final double progress;
  final List<Color> colors;
  final Color ink;
  final Color grid;
  final Color surface;
  final int? selected;

  static const _left = 40.0;
  static const _bottom = 24.0;
  static const _top = 8.0;

  static Rect _plot(Size size) =>
      Rect.fromLTRB(_left, _top, size.width - 6, size.height - _bottom);

  static (double, double) _range(ChartSpec chart) {
    final all = [for (final s in chart.series) ...s.values];
    var hi = all.fold<double>(0, math.max);
    var lo = all.fold<double>(0, math.min);
    if (hi == lo) hi = lo + 1;
    // Round gridlines (0, 100, 200…) instead of 117.5, 235…
    final raw = (hi - lo) / 4;
    final magnitude = math
        .pow(10, (math.log(raw) / math.ln10).floor())
        .toDouble();
    final step =
        [1.0, 2.0, 2.5, 5.0, 10.0].firstWhere((m) => m * magnitude >= raw) *
        magnitude;
    hi = (hi / step).ceil() * step;
    lo = (lo / step).floor() * step;
    return (lo, hi);
  }

  /// Which label a tap at [at] is on, or null.
  static int? labelAt(ChartSpec chart, ChartKind kind, Size size, Offset at) {
    final n = chart.labels.length;
    if (kind == ChartKind.pie) {
      final center = Offset(size.width / 2, size.height / 2);
      final radius = math.min(size.width, size.height) / 2 - 6;
      final d = at - center;
      if (d.distance > radius + 8) return null;
      var angle = math.atan2(d.dy, d.dx) + math.pi / 2;
      if (angle < 0) angle += 2 * math.pi;
      final values = chart.series.first.values;
      final total = values.fold<double>(0, (a, b) => a + b.abs());
      if (total == 0) return null;
      var start = 0.0;
      for (var i = 0; i < n; i++) {
        final sweep = values[i].abs() / total * 2 * math.pi;
        if (angle >= start && angle < start + sweep) return i;
        start += sweep;
      }
      return null;
    }
    final plot = _plot(size);
    if (at.dx < plot.left - 8 || at.dx > plot.right + 8) return null;
    final slot = plot.width / n;
    return ((at.dx - plot.left) / slot).floor().clamp(0, n - 1);
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at, {
    double size = 10.5,
    Color? color,
    double maxWidth = 80,
    TextAlign align = TextAlign.center,
    bool bold = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: font,
          fontSize: size,
          color: color ?? ink,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: align,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    final dx = switch (align) {
      TextAlign.right || TextAlign.end => at.dx - painter.width,
      TextAlign.left || TextAlign.start => at.dx,
      _ => at.dx - painter.width / 2,
    };
    painter.paint(canvas, Offset(dx, at.dy));
  }

  String _short(double v) {
    final a = v.abs();
    if (a >= 1e6) return '${(v / 1e6).toStringAsFixed(1)}M';
    if (a >= 1e4) return '${(v / 1e3).toStringAsFixed(0)}k';
    if (a >= 1e3) return '${(v / 1e3).toStringAsFixed(1)}k';
    return v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (kind == ChartKind.pie) {
      _pie(canvas, size);
      return;
    }
    final plot = _plot(size);
    final (lo, hi) = _range(chart);
    double y(double v) => plot.bottom - (v - lo) / (hi - lo) * plot.height;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var k = 0; k <= 4; k++) {
      final v = lo + (hi - lo) * k / 4;
      final gy = y(v);
      canvas.drawLine(Offset(plot.left, gy), Offset(plot.right, gy), gridPaint);
      _text(
        canvas,
        _short(v),
        Offset(plot.left - 6, gy - 7),
        align: TextAlign.right,
        maxWidth: _left - 6,
      );
    }
    final n = chart.labels.length;
    final slot = plot.width / n;
    final step = n > 8 ? 2 : 1;
    for (var i = 0; i < n; i += step) {
      _text(
        canvas,
        chart.labels[i],
        Offset(plot.left + slot * (i + .5), plot.bottom + 6),
        maxWidth: slot * step - 2,
        bold: selected == i,
        color: selected == i ? colors.first : null,
      );
    }
    if (selected != null) {
      canvas.drawRect(
        Rect.fromLTWH(
          plot.left + slot * selected!,
          plot.top,
          slot,
          plot.height,
        ),
        Paint()..color = grid,
      );
    }
    final zero = y(math.max(lo, math.min(0, hi)));
    if (kind == ChartKind.bar) {
      final count = chart.series.length;
      final group = slot * .72;
      final barWidth = math.max(3.0, (group - 2 * (count - 1)) / count);
      for (var i = 0; i < n; i++) {
        for (var s = 0; s < count; s++) {
          final v = chart.series[s].values[i] * progress;
          final x =
              plot.left + slot * i + (slot - group) / 2 + s * (barWidth + 2);
          final top = y(v);
          final rect = Rect.fromLTRB(
            x,
            math.min(top, zero),
            x + barWidth,
            math.max(top, zero),
          );
          final up = v >= 0;
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              rect,
              topLeft: up ? const Radius.circular(4) : Radius.zero,
              topRight: up ? const Radius.circular(4) : Radius.zero,
              bottomLeft: up ? Radius.zero : const Radius.circular(4),
              bottomRight: up ? Radius.zero : const Radius.circular(4),
            ),
            Paint()
              ..color = colors[s].withValues(
                alpha: selected == null || selected == i ? 1 : .45,
              ),
          );
        }
      }
    } else {
      for (var s = 0; s < chart.series.length; s++) {
        final values = chart.series[s].values;
        final points = [
          for (var i = 0; i < n; i++)
            Offset(plot.left + slot * (i + .5), y(values[i])),
        ];
        final path = Path();
        for (final (i, p) in points.indexed) {
          i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        }
        // The line draws itself from the first point to the last.
        for (final metric in path.computeMetrics()) {
          canvas.drawPath(
            metric.extractPath(0, metric.length * progress),
            Paint()
              ..color = colors[s]
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
        }
        final shown = (n * progress).ceil();
        for (var i = 0; i < math.min(shown, n); i++) {
          final big = selected == i;
          canvas.drawCircle(points[i], big ? 6 : 4, Paint()..color = surface);
          canvas.drawCircle(
            points[i],
            big ? 4.5 : 3,
            Paint()..color = colors[s],
          );
        }
      }
    }
  }

  void _pie(Canvas canvas, Size size) {
    final values = chart.series.first.values;
    final total = values.fold<double>(0, (a, b) => a + b.abs());
    if (total == 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 6;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i].abs() / total * 2 * math.pi * progress;
      final pop = selected == i ? 6.0 : 0.0;
      final mid = start + sweep / 2;
      final c = center + Offset(math.cos(mid), math.sin(mid)) * pop;
      final rect = Rect.fromCircle(center: c, radius: radius);
      canvas.drawArc(
        rect,
        start,
        sweep,
        true,
        Paint()..color = colors[i % colors.length],
      );
      // A thin gap between slices.
      canvas.drawArc(
        rect,
        start,
        sweep,
        true,
        Paint()
          ..color = surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      start += sweep;
    }
    // A donut: the middle shows the total.
    canvas.drawCircle(center, radius * .55, Paint()..color = surface);
    if (progress > .6) {
      _text(
        canvas,
        chart.format(selected == null ? total : values[selected!]),
        center - const Offset(0, 8),
        size: 13,
        bold: true,
        maxWidth: radius,
      );
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.progress != progress ||
      old.kind != kind ||
      old.selected != selected ||
      old.chart != chart ||
      old.colors != colors;
}
