/// Numbers hidden in an AI answer, ready to draw as a chart.
///
/// An answer that lists many rows ("10 students who owe the most", "fees by class") is hard to read as text. The server
/// already sends the figures: as `meta` ("Outstanding": "₹66,34,731"), as detail lines ("Owes ₹200"), as `label`/`value`
/// pairs, or as table rows of numbers. This reads them, so the app can offer a chart without asking the server again.
library;

/// How a metric is drawn.
enum ChartKind { auto, donut, bars }

class ChartPoint {
  const ChartPoint(this.label, this.value);
  final String label;
  final double value;
}

/// One thing that can be charted across the rows: "Outstanding", "Students owing", ...
class ChartMetric {
  const ChartMetric(this.name, this.unit, this.points);
  final String name;

  /// `₹`, `%` or empty (a count).
  final String unit;
  final List<ChartPoint> points;

  /// Slices of a whole only make sense for amounts and counts; a rate ("1.7%") is compared, not added up.
  bool get partOfWhole => unit != '%';

  double get total => points.fold(0, (a, p) => a + p.value);
}

class ChartSpec {
  const ChartSpec(this.metrics);
  final List<ChartMetric> metrics;

  /// Fewer than this many rows is not worth a chart.
  static const minPoints = 3;

  /// Words in a field name that mark an identifier, a contact detail or a class label rather than a measure.
  static final _notAMeasure = RegExp(
    r'\b(id|ids|no|number|mobile|phone|contact|year|class|std|standard|division|section|roll|grade|gr|code|pin|pincode|sr|sort|order|rank|position)\b',
    caseSensitive: false,
  );

  static final _line = RegExp(r'^(.+?)\s+(₹?\s*-?[\d,]+(?:\.\d+)?\s*%?)$');

  /// Reads a section of the server's answer. Null when it holds nothing worth charting.
  ///
  /// By default a measure whose rows are all equal is skipped (nothing to compare); [allowEqual] keeps it, for when the
  /// person asked for the chart in so many words.
  static ChartSpec? fromSection(Map section, {bool allowEqual = false}) {
    final byMetric = <String, List<ChartPoint>>{};
    final unitOf = <String, String>{};

    void add(String metric, String label, Object? raw) {
      final n = parseNumber(raw);
      if (n == null ||
          label.trim().isEmpty ||
          metric.trim().isEmpty ||
          _notAMeasure.hasMatch(metric))
        return;
      byMetric
          .putIfAbsent(metric, () => [])
          .add(ChartPoint(label.trim(), n.$1));
      unitOf.putIfAbsent(metric, () => n.$2);
    }

    final items = section['items'];
    if (items is List) {
      for (final it in items) {
        if (it is! Map) continue;
        final label = '${it['title'] ?? it['label'] ?? it['name'] ?? ''}';
        if (it['meta'] is Map) {
          (it['meta'] as Map).forEach((k, v) => add('$k', label, v));
        }
        if (it['lines'] is List) {
          for (final l in it['lines'] as List) {
            final m = _line.firstMatch('$l'.trim());
            if (m != null) add(m.group(1)!, label, m.group(2));
          }
        }
        // Label / value pairs ("Figures": academic year, fee accounts, total demand...) are deliberately not charted: they
        // are unrelated measures, and slices of a year, a count and an amount mean nothing together.
      }
    }

    final rows = section['rows'];
    if (rows is List) {
      for (final r in rows) {
        if (r is! Map) continue;
        String? label;
        for (final k in const [
          'name',
          'title',
          'label',
          'student_name',
          'standard_name',
        ]) {
          if ('${r[k] ?? ''}'.trim().isNotEmpty && parseNumber(r[k]) == null) {
            label = '${r[k]}';
            break;
          }
        }
        if (label == null) continue;
        r.forEach((k, v) {
          if (v is num || v is String) add(_prettify('$k'), label!, v);
        });
      }
    }

    final metrics = <ChartMetric>[];
    byMetric.forEach((name, points) {
      final distinct = points.map((p) => p.value).toSet().length;
      if (points.length >= minPoints &&
          (distinct >= 2 || allowEqual) &&
          points.any((p) => p.value > 0)) {
        metrics.add(ChartMetric(name, unitOf[name] ?? '', points));
      }
    });
    if (metrics.isEmpty) return null;
    // The measure with the most rows first, amounts before counts before rates.
    metrics.sort((a, b) {
      final byCount = b.points.length.compareTo(a.points.length);
      return byCount != 0 ? byCount : _rank(a.unit).compareTo(_rank(b.unit));
    });
    return ChartSpec(metrics);
  }

  static int _rank(String unit) => unit == '₹' ? 0 : (unit.isEmpty ? 1 : 2);

  static String _prettify(String key) {
    final t = key.replaceAll('_', ' ').trim();
    return t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';
  }

  /// "₹66,34,731" -> (6634731, "₹"); "1.7%" -> (1.7, "%"); "210" -> (210, ""); anything else null.
  static (double, String)? parseNumber(Object? v) {
    if (v is num) return (v.toDouble(), '');
    final s = '${v ?? ''}'.trim();
    if (s.isEmpty) return null;
    final unit = s.contains('₹') ? '₹' : (s.endsWith('%') ? '%' : '');
    final cleaned = s.replaceAll(RegExp(r'[₹,%\s]'), '');
    if (!RegExp(r'^-?\d+(\.\d+)?$').hasMatch(cleaned)) return null;
    final n = double.tryParse(cleaned);
    return n == null ? null : (n, unit);
  }
}
