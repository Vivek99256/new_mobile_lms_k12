import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/legacy_api.dart';
import 'chart_spec.dart';

/// One block of a reply: an optional title, then text, a list of lines, or table rows.
class ChatSection {
  const ChatSection({
    this.title = '',
    this.body = '',
    this.items = const [],
    this.rows = const [],
    this.chart,
    this.askedChart,
    this.kind = ChartKind.auto,
    this.chartOnly = false,
  });
  final String title;
  final String body;
  final List<String> items;

  /// The figures in this section, when there are enough of them to draw (see [ChartSpec]).
  final ChartSpec? chart;

  /// The same figures including measures whose rows are all equal; drawn only when the person asks for a chart.
  final ChartSpec? askedChart;

  /// Which chart to open with (circle / bars); auto picks by the data.
  final ChartKind kind;

  /// Show only the chart: this is the answer to "show it as a chart", and the list is already above.
  final bool chartOnly;

  /// Table rows, each already flattened to "Label: value  ·  Label: value".
  final List<String> rows;

  bool get isEmpty =>
      title.isEmpty &&
      body.isEmpty &&
      items.isEmpty &&
      rows.isEmpty &&
      chart == null;
}

class ChatMessage {
  ChatMessage.user(this.text)
    : mine = true,
      headline = '',
      sections = const [],
      followUps = const [],
      error = false;

  ChatMessage.bot({
    this.headline = '',
    this.sections = const [],
    this.followUps = const [],
    this.error = false,
  }) : mine = false,
       text = '';

  final bool mine;

  /// What the user typed.
  final String text;

  /// The assistant's one-line answer, then its detail blocks and suggested next questions.
  final String headline;
  final List<ChatSection> sections;
  final List<String> followUps;
  final bool error;
}

/// The assistant behind `POST /api/ai/ask` (the same pipeline the web chat panel uses). The server keeps the
/// thread, so each turn sends back the `conversation_id` it returned and follow-ups keep their context.
class AiChatController extends ChangeNotifier {
  AiChatController(this._api, {this.module});
  final LegacyApi _api;

  /// The server module the questions are answered in (null lets the server choose).
  final String? module;

  final List<ChatMessage> messages = [];
  bool sending = false;
  int? _conversationId;

  /// The last question, kept so a failed turn can be retried.
  String? _lastQuestion;

  Future<void> send(String raw) async {
    final q = raw.trim();
    if (q.isEmpty || sending) return;
    _lastQuestion = q;
    messages.add(ChatMessage.user(q));

    // "Show it as a circle chart" about the answer just given needs no new question: the figures are already here.
    final charted = _chartOfLastAnswer(q);
    if (charted != null) {
      messages.add(charted);
      notifyListeners();
      return;
    }

    sending = true;
    notifyListeners();
    try {
      final res = await _api.post(
        '/api/ai/ask',
        withIdentity: false,
        body: {
          'question': _questionForServer(
            q.length > 1000 ? q.substring(0, 1000) : q,
          ),
          if (_conversationId != null) 'conversation_id': _conversationId,
          'language': 'en',
          if (_moduleFor(q) != null) 'module': _moduleFor(q),
        },
      );
      if (!LegacyApi.ok(res)) {
        final msg = LegacyApi.messageOf(
          res,
          'The assistant could not answer that.',
        );
        messages.add(ChatMessage.bot(headline: msg, error: true));
      } else {
        final data = res['data'];
        final d = data is Map ? data : const {};
        final conv = d['conversation'];
        if (conv is Map && conv['id'] != null)
          _conversationId = int.tryParse('${conv['id']}') ?? _conversationId;
        final answer = d['answer'] is Map ? d['answer'] as Map : const {};
        // The backend prefixes a "could not match a specific lookup" disclaimer when it falls back to an overview;
        // the overview's own figures follow it, so show those on their own.
        var headline = '${answer['headline'] ?? res['message'] ?? ''}'.trim();
        final stripped = headline
            .replaceFirst(
              RegExp(
                r'^I could not match that to a specific lookup[^.]*\.\s*',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
        if (stripped.isNotEmpty)
          headline = stripped[0].toUpperCase() + stripped.substring(1);
        final sections = <ChatSection>[
          for (final s
              in (answer['sections'] is List
                  ? answer['sections'] as List
                  : const []))
            if (s is Map && !_isPlumbing(s)) _section(s),
        ].where((s) => !s.isEmpty && !_isProvenance(s)).toList();
        final followUps = [
          for (final f
              in (answer['follow_ups'] is List
                  ? answer['follow_ups'] as List
                  : const []))
            if (f is String && f.trim().isNotEmpty)
              f.trim()
            else if (f is Map &&
                '${f['label'] ?? f['question'] ?? ''}'.trim().isNotEmpty)
              '${f['label'] ?? f['question']}'.trim(),
        ].take(4).toList();
        final stoppedAtPlanning =
            sections.length == 1 &&
            sections.first.title == 'Where it stopped' &&
            sections.first.body.startsWith('Planning');
        messages.add(
          ChatMessage.bot(
            headline: headline.isEmpty && sections.isEmpty
                ? 'I could not answer that.'
                : headline,
            // "Planning — The question was not scoped to a module…" is the server's trace, not an answer. Say plainly what
            // happened, and what does work.
            sections: stoppedAtPlanning
                ? const [
                    ChatSection(
                      title: 'Not available yet',
                      body:
                          'The assistant cannot look that up yet. It can answer about students, fees, attendance, admissions and other school records, and general questions. Try asking it another way, or pick a suggestion below.',
                    ),
                  ]
                : sections,
            followUps: followUps,
          ),
        );
      }
    } on ApiException catch (e) {
      messages.add(ChatMessage.bot(headline: e.message, error: true));
    } catch (_) {
      messages.add(
        ChatMessage.bot(
          headline: 'Something went wrong. Try again.',
          error: true,
        ),
      );
    } finally {
      sending = false;
      notifyListeners();
    }
  }

  static final _chartWord = RegExp(
    r'\b(charts?|graphs?|pie|circle|circles|circular|donut|doughnut|bars?|plot|visuali[sz]e)\b',
    caseSensitive: false,
  );
  static final _circleWord = RegExp(
    r'\b(pie|circle|circles|circular|donut|doughnut)\b',
    caseSensitive: false,
  );

  /// A chart of the figures in the last answer, when [question] asks for one and that answer has figures to draw.
  ChatMessage? _chartOfLastAnswer(String question) {
    if (!_chartWord.hasMatch(question)) return null;
    for (final m in messages.reversed) {
      if (m.mine || m.error) continue;
      for (final s in m.sections) {
        final chart = s.chart ?? s.askedChart;
        if (chart == null) continue;
        final kind = _circleWord.hasMatch(question)
            ? ChartKind.donut
            : (RegExp(
                    r'\b(bars?|graphs?)\b',
                    caseSensitive: false,
                  ).hasMatch(question)
                  ? ChartKind.bars
                  : ChartKind.auto);
        return ChatMessage.bot(
          headline: kind == ChartKind.bars
              ? 'Here is the data above as a bar chart.'
              : 'Here is the data above as a circle chart.',
          sections: [
            ChatSection(
              title: s.title,
              chart: chart,
              kind: kind,
              chartOnly: true,
            ),
          ],
        );
      }
      break; // only the answer just before; an older one is not "the above data"
    }
    return null;
  }

  static final _aboutStudents = RegExp(
    r'\b(students?|pupils?|child|children|strength)\b',
    caseSensitive: false,
  );

  /// The screen's module is a default, not a rule. Declared on every question it read "how many subjects on standard 6?"
  /// as a question about students and answered "244 students." with a roster. It is sent only when the question is about
  /// students (a total count needs the Students module); any other question is left for the server to route by its words.
  String? _moduleFor(String question) => module == null
      ? null
      : (_aboutStudents.hasMatch(question) ? module : null);

  /// A chart asked for after an answer about students that held no figures (a list of names): the server is asked for
  /// the number of students in each class, which is what such a chart is of. Everything else is sent as typed.
  String _questionForServer(String q) =>
      _chartWord.hasMatch(q) && _lastAnswerWasAboutStudents()
      ? 'How many students are there in each class?'
      : q;

  bool _lastAnswerWasAboutStudents() {
    for (final m in messages.reversed) {
      if (m.mine || m.error) continue;
      return RegExp(
        r'\bstudents?\b',
        caseSensitive: false,
      ).hasMatch(m.headline);
    }
    return false;
  }

  /// Asks the last question again after a failure (the failed reply is dropped first).
  Future<void> retry() async {
    final q = _lastQuestion;
    if (q == null || sending) return;
    if (messages.isNotEmpty && !messages.last.mine) messages.removeLast();
    if (messages.isNotEmpty && messages.last.mine) messages.removeLast();
    await send(q);
  }

  void newChat() {
    messages.clear();
    _conversationId = null;
    _lastQuestion = null;
    notifyListeners();
  }

  static String _flat(dynamic v) {
    if (v == null) return '';
    if (v is Map) {
      // A record with a name reads as "NAME  ·  Id: 12", not "Title: NAME  ·  Id: 12".
      for (final k in const ['name', 'title', 'label', 'student_name']) {
        final lead = '${v[k] ?? ''}'.trim();
        if (lead.isEmpty || v[k] is Map || v[k] is List) continue;
        final rest = v.entries
            .where(
              (e) =>
                  e.key != k &&
                  // A database id is for the app, not the reader ("Id: 38").
                  '${e.key}'.toLowerCase() != 'id' &&
                  '${e.value}'.trim().isNotEmpty &&
                  e.value is! Map &&
                  e.value is! List,
            )
            .map((e) => '${_label(e.key)}: ${e.value}');
        // A record carries its figures in `lines` ("Owes ₹200") and `meta` ({"Outstanding": "₹66,34,731"}); they used to
        // be dropped, which left a list of bare names. Contact lines (masked phone / e-mail) are not part of the answer.
        final lines = v['lines'] is List
            ? [
                for (final l in v['lines'] as List)
                  if ('$l'.trim().isNotEmpty &&
                      !RegExp(
                        r'^(sms to|email|whatsapp)\b',
                        caseSensitive: false,
                      ).hasMatch('$l'.trim()))
                    '$l'.trim(),
              ]
            : const <String>[];
        final meta = v['meta'] is Map
            ? [
                for (final e in (v['meta'] as Map).entries)
                  if ('${e.value}'.trim().isNotEmpty) '${e.key}: ${e.value}',
              ]
            : const <String>[];
        return [lead, ...rest, ...lines, ...meta].join('  ·  ');
      }
      return v.entries
          .where(
            (e) =>
                '${e.value}'.trim().isNotEmpty &&
                e.value is! Map &&
                e.value is! List,
          )
          .map((e) => '${_label(e.key)}: ${e.value}')
          .join('  ·  ');
    }
    if (v is List) return v.map(_flat).where((e) => e.isNotEmpty).join(', ');
    return '$v'.trim();
  }

  /// A "Figures" block that only repeats how the lookup was run (academic year, rows returned, limit): the reader needs
  /// none of it.
  static bool _isPlumbing(Map s) {
    final items = s['items'];
    if (s['type'] != 'key_values' || items is! List || items.isEmpty)
      return false;
    final plumbing = RegExp(
      r'^(academic year|returned count|limit|offset|page|returned|count returned)$',
      caseSensitive: false,
    );
    return items.every(
      (i) => i is Map && plumbing.hasMatch('${i['label'] ?? ''}'.trim()),
    );
  }

  /// "Where this came from" is a note about the backend's lookup, not part of the answer.
  static bool _isProvenance(ChatSection s) => RegExp(
    r'^(where this came from|source|sources|evidence from live queries)$',
    caseSensitive: false,
  ).hasMatch(s.title);

  static String _label(Object? k) {
    final t = '$k'.replaceAll('_', ' ').trim();
    return t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';
  }

  static ChatSection _section(Map s) {
    final items = s['items'] is List
        ? [for (final i in s['items'] as List) _flat(i)]
        : <String>[];
    final rows = s['rows'] is List
        ? [for (final r in s['rows'] as List) _flat(r)]
        : <String>[];
    return ChatSection(
      title: '${s['title'] ?? ''}'.trim(),
      body: '${s['body'] ?? s['text'] ?? ''}'.trim(),
      items: items.where((e) => e.isNotEmpty).toList(),
      rows: rows.where((e) => e.isNotEmpty).toList(),
      chart: ChartSpec.fromSection(s),
      askedChart: ChartSpec.fromSection(s, allowEqual: true),
    );
  }
}
