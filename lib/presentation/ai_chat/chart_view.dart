import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/native_screens.dart' show formatIndian;
import '../../ui/theme.dart';
import 'chart_spec.dart';

/// Distinct, readable on both light and dark; the last one (grey) is always "Others".
const _palette = <Color>[
  Color(0xFF6366F1),
  Color(0xFF0EA5E9),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFFEF4444),
  Color(0xFF8B5CF6),
  Color(0xFF14B8A6),
  Color(0xFFEC4899),
];
const _others = Color(0xFF94A3B8);

String chartValue(double v, String unit) {
  if (unit == '₹') return '₹${formatIndian(v)}';
  if (unit == '%') return '${v.toStringAsFixed(v % 1 == 0 ? 0 : 1)}%';
  return formatIndian(v, decimals: v % 1 == 0 ? 0 : 1);
}

/// The same figure short enough for the middle of the circle: ₹1.2 Cr, ₹3.4 L, 12,500.
String chartCompact(double v, String unit) {
  String one(double x) =>
      x.toStringAsFixed(x >= 100 ? 0 : 1).replaceFirst(RegExp(r'\.0$'), '');
  final prefix = unit == '₹' ? '₹' : '';
  if (unit == '%') return chartValue(v, unit);
  if (v.abs() >= 1e7) return '$prefix${one(v / 1e7)} Cr';
  if (v.abs() >= 1e5) return '$prefix${one(v / 1e5)} L';
  return '$prefix${formatIndian(v, decimals: v % 1 == 0 ? 0 : 1)}';
}

/// A chart of one answer: a circle (share of the whole) or bars (compare rows), with the measure to chart chosen from the
/// chips when the rows carry more than one. A long list is read at a glance here, and the exact figures stay below it.
class ChatChartBlock extends StatefulWidget {
  const ChatChartBlock({
    super.key,
    required this.spec,
    this.kind = ChartKind.auto,
  });
  final ChartSpec spec;
  final ChartKind kind;

  @override
  State<ChatChartBlock> createState() => _ChatChartBlockState();
}

class _ChatChartBlockState extends State<ChatChartBlock> {
  int _metric = 0;
  ChartKind? _picked;

  ChartMetric get _m => widget.spec.metrics[_metric];

  ChartKind get _kind {
    final want = _picked ?? widget.kind;
    if (want == ChartKind.donut && _m.partOfWhole) return ChartKind.donut;
    if (want == ChartKind.bars) return ChartKind.bars;
    // Auto: a circle for a handful of slices of a whole, bars for the rest.
    return _m.partOfWhole && _m.points.length <= 12
        ? ChartKind.donut
        : ChartKind.bars;
  }

  @override
  Widget build(BuildContext context) {
    final metrics = widget.spec.metrics;
    final kind = _kind;
    Widget toggle(
      ChartKind k,
      IconData icon,
      String tip, {
      bool enabled = true,
    }) {
      final on = kind == k;
      return Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: enabled ? () => setState(() => _picked = k) : null,
          child: Container(
            width: 38,
            height: 34,
            decoration: BoxDecoration(
              color: on ? Brand.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: on ? Brand.primary : Brand.line),
            ),
            child: Icon(
              icon,
              size: 19,
              color: on ? Colors.white : (enabled ? Brand.ink2 : Brand.border),
            ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Brand.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _m.name,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Brand.ink,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              toggle(
                ChartKind.donut,
                Icons.donut_large_rounded,
                'Circle chart',
                enabled: _m.partOfWhole,
              ),
              const SizedBox(width: 6),
              toggle(ChartKind.bars, Icons.bar_chart_rounded, 'Bar chart'),
            ],
          ),
          if (metrics.length > 1) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < metrics.length; i++)
                  ChoiceChip(
                    label: Text(
                      metrics[i].name,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: i == _metric ? Colors.white : Brand.ink2,
                      ),
                    ),
                    selected: i == _metric,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selectedColor: Brand.primary,
                    backgroundColor: Brand.field,
                    side: BorderSide.none,
                    onSelected: (_) => setState(() => _metric = i),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (kind == ChartKind.donut)
            _Donut(metric: _m)
          else
            _Bars(metric: _m),
        ],
      ),
    );
  }
}

/// The slices of a circle: the biggest few by name, and everything smaller together as "Others".
List<ChartPoint> _slices(ChartMetric m, {int keep = 6}) {
  final sorted = [...m.points]..sort((a, b) => b.value.compareTo(a.value));
  if (sorted.length <= keep + 1) return sorted;
  final head = sorted.take(keep).toList();
  final rest = sorted.skip(keep);
  return [
    ...head,
    ChartPoint(
      'Others (${rest.length})',
      rest.fold<double>(0, (a, p) => a + p.value),
    ),
  ];
}

Color _colorAt(int i, bool isOthers) =>
    isOthers ? _others : _palette[i % _palette.length];

class _Donut extends StatelessWidget {
  const _Donut({required this.metric});
  final ChartMetric metric;

  @override
  Widget build(BuildContext context) {
    final slices = _slices(metric);
    final total = slices.fold<double>(0, (a, p) => a + p.value);
    final lastIsOthers =
        slices.isNotEmpty && slices.last.label.startsWith('Others (');
    Color color(int i) => _colorAt(i, lastIsOthers && i == slices.length - 1);

    return Column(
      children: [
        SizedBox(
          height: 170,
          width: 170,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size(170, 170),
                painter: _DonutPainter([
                  for (var i = 0; i < slices.length; i++)
                    (slices[i].value, color(i)),
                ], Brand.field),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    chartCompact(total, metric.unit),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Brand.ink,
                    ),
                  ),
                  Text(
                    'total',
                    style: TextStyle(fontSize: 11.5, color: Brand.ink3),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < slices.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color(i),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    slices[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: Brand.ink2),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  chartValue(slices[i].value, metric.unit),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Brand.ink,
                  ),
                ),
                SizedBox(
                  width: 46,
                  child: Text(
                    total == 0
                        ? ''
                        : '${(slices[i].value / total * 100).toStringAsFixed(slices[i].value / total * 100 < 10 ? 1 : 0)}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12, color: Brand.ink3),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.slices, this.track);
  final List<(double, Color)> slices;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 26.0;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);

    final total = slices.fold<double>(0, (a, s) => a + s.$1);
    if (total <= 0) return;
    var start = -math.pi / 2;
    // A hairline gap between slices; a single slice is drawn as a whole ring.
    final gap = slices.length > 1 ? 0.03 : 0.0;
    for (final s in slices) {
      final sweep = s.$1 / total * math.pi * 2;
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = s.$2;
      canvas.drawArc(rect, start + gap / 2, math.max(0, sweep - gap), false, p);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.slices != slices || old.track != track;
}

class _Bars extends StatelessWidget {
  const _Bars({required this.metric});
  final ChartMetric metric;

  @override
  Widget build(BuildContext context) {
    final sorted = [...metric.points]
      ..sort((a, b) => b.value.compareTo(a.value));
    final shown = sorted.take(10).toList();
    final max = shown.isEmpty
        ? 1.0
        : shown.first.value.abs().clamp(1e-9, double.infinity);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < shown.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        shown[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: Brand.ink2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      chartValue(shown[i].value, metric.unit),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Brand.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LayoutBuilder(
                    builder: (_, c) => Stack(
                      children: [
                        Container(
                          height: 8,
                          width: c.maxWidth,
                          color: Brand.field,
                        ),
                        Container(
                          height: 8,
                          width: (c.maxWidth * (shown[i].value.abs() / max))
                              .clamp(2.0, c.maxWidth),
                          color: _palette[i % _palette.length],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (sorted.length > shown.length)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Top ${shown.length} of ${sorted.length} shown',
              style: TextStyle(fontSize: 11.5, color: Brand.ink3),
            ),
          ),
      ],
    );
  }
}
