import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:new_mobile_lms_k12/core/legacy_api.dart';
import 'package:new_mobile_lms_k12/core/session.dart';
import 'package:new_mobile_lms_k12/presentation/ai_chat/ai_chat_controller.dart';
import 'package:new_mobile_lms_k12/presentation/ai_chat/chart_spec.dart';
import 'package:new_mobile_lms_k12/presentation/ai_chat/chart_view.dart';
import 'package:new_mobile_lms_k12/ui/theme.dart';

Map<String, dynamic> _classes() => {
  'type': 'records',
  'title': 'Classes with most pending',
  'items': [
    for (final (i, n) in [
      ('Class 6', 6634731),
      ('Class 7', 6169365),
      ('Class 8', 4100000),
      ('Class 9', 2500000),
    ].indexed)
      {
        'title': n.$1,
        'lines': <String>[],
        'meta': {
          'Outstanding': '₹${n.$2}',
          'Students owing': '${210 - i * 20}',
          'Collection rate': '${1 + i}.5%',
        },
        'id': 39 + i,
      },
  ],
};

class _Fake extends http.BaseClient {
  _Fake(this.reply);
  final Object? reply;
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(reply))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

LegacyApi _api(_Fake c) => LegacyApi(
  Session(
    token: 't',
    userId: 7,
    subInstituteId: 3,
    clientId: 1,
    userProfileId: 1,
    userProfileName: 'Admin',
    name: 'A',
    email: 'a@x.test',
    schoolName: 'S',
    mobileSyear: '2025',
    raw: const {},
  ),
  client: c,
);

void main() {
  group('reading figures from an answer', () {
    test('meta values become metrics: amounts, counts and a rate', () {
      final spec = ChartSpec.fromSection(_classes())!;
      final names = spec.metrics.map((m) => m.name).toList();
      expect(
        names,
        containsAll(['Outstanding', 'Students owing', 'Collection rate']),
      );
      final out = spec.metrics.firstWhere((m) => m.name == 'Outstanding');
      expect(out.unit, '₹');
      expect(out.points.first.label, 'Class 6');
      expect(out.points.first.value, 6634731);
      expect(
        spec.metrics.firstWhere((m) => m.name == 'Collection rate').partOfWhole,
        isFalse,
      );
    });

    test('"Owes ₹200" lines are read, ids and contacts are not', () {
      final spec = ChartSpec.fromSection({
        'type': 'records',
        'items': [
          for (final (i, n) in ['A', 'B', 'C', 'D'].indexed)
            {
              'title': 'Student $n',
              'lines': [
                'Student ID 32166$i',
                'Class Class 9',
                'Owes ₹${200 + i * 50}',
                'SMS to ******2966',
              ],
              'meta': <String, dynamic>{},
            },
        ],
      })!;
      expect(spec.metrics.map((m) => m.name), ['Owes']);
      expect(spec.metrics.single.points.map((p) => p.value), [
        200,
        250,
        300,
        350,
      ]);
    });

    test(
      'table rows of numbers work; label / value pairs of unrelated figures are not charted',
      () {
        expect(
          ChartSpec.fromSection({
            'items': [
              {'label': 'Academic year', 'value': '2022'},
              {'label': 'Fee accounts', 'value': '1390'},
              {'label': 'Total demand', 'value': '₹4,01,00,378'},
            ],
          }),
          isNull,
        );

        final rows = ChartSpec.fromSection({
          'rows': [
            {'standard_name': 'Class 1', 'students': 40, 'boys': 22},
            {'standard_name': 'Class 2', 'students': 38, 'boys': 20},
            {'standard_name': 'Class 3', 'students': 45, 'boys': 25},
          ],
        })!;
        expect(
          rows.metrics.map((m) => m.name),
          containsAll(['Students', 'Boys']),
        );
      },
    );

    test('the middle of a circle shows a short total', () {
      expect(chartCompact(120086040.1, '₹'), '₹12 Cr');
      expect(chartCompact(450000, '₹'), '₹4.5 L');
      expect(chartCompact(1383, ''), '1,383');
    });

    test('too few rows, equal values or only identifiers give no chart', () {
      expect(
        ChartSpec.fromSection({
          'items': [
            {
              'title': 'A',
              'meta': {'Total': '5'},
            },
            {
              'title': 'B',
              'meta': {'Total': '9'},
            },
          ],
        }),
        isNull,
      );
      expect(
        ChartSpec.fromSection({
          'items': [
            for (final n in ['A', 'B', 'C'])
              {
                'title': n,
                'lines': ['Owes ₹200'],
                'meta': <String, dynamic>{},
              },
          ],
        }),
        isNull,
        reason: 'all the same: nothing to compare',
      );
      expect(
        ChartSpec.fromSection({
          'items': [
            for (final (i, n) in ['A', 'B', 'C'].indexed)
              {
                'title': n,
                'lines': ['Student ID 1$i', 'Mobile 99000000$i'],
                'meta': <String, dynamic>{},
              },
          ],
        }),
        isNull,
      );
    });
  });

  group('asking for a chart', () {
    Map<String, dynamic> answer() => {
      'success': true,
      'data': {
        'conversation': {'id': 1},
        'answer': {
          'headline': 'Across 4 classes, money is outstanding.',
          'sections': [_classes()],
        },
      },
    };

    test('the answer itself carries a chart on its section', () async {
      final c = AiChatController(_api(_Fake(answer())));
      await c.send('Show fee collection class-wise');
      expect(c.messages.last.sections.first.chart, isNotNull);
    });

    test(
      '"show me on circle charts of above data" is answered from the data above, without asking the server again',
      () async {
        final fake = _Fake(answer());
        final c = AiChatController(_api(fake));
        await c.send('Show fee collection class-wise');
        expect(fake.calls, 1);

        await c.send('show me on circle charts of above data');
        expect(fake.calls, 1, reason: 'no second request');
        final last = c.messages.last;
        expect(last.mine, isFalse);
        expect(last.headline, contains('circle chart'));
        expect(last.sections.single.chartOnly, isTrue);
        expect(last.sections.single.kind, ChartKind.donut);
      },
    );

    test(
      'a chart request with no figures above goes to the server as a normal question',
      () async {
        final fake = _Fake({
          'success': true,
          'data': {
            'answer': {'headline': 'Hi'},
          },
        });
        final c = AiChatController(_api(fake));
        await c.send('show attendance as a pie chart');
        expect(fake.calls, 1);
      },
    );

    test(
      'an explicit request is drawn even when every row has the same figure',
      () async {
        final c = AiChatController(
          _api(
            _Fake({
              'success': true,
              'data': {
                'answer': {
                  'headline': '10 students owe fees.',
                  'sections': [
                    {
                      'type': 'records',
                      'title': 'Students',
                      'items': [
                        for (final n in ['A', 'B', 'C', 'D'])
                          {
                            'title': 'Student $n',
                            'lines': ['Owes ₹200'],
                            'meta': <String, dynamic>{},
                          },
                      ],
                    },
                  ],
                },
              },
            }),
          ),
        );
        await c.send('Which students have pending fees?');
        expect(
          c.messages.last.sections.first.chart,
          isNull,
          reason: 'not offered unasked: nothing to compare',
        );

        await c.send('show me on circle charts of above data');
        expect(
          c.messages.last.sections.single.chart ??
              c.messages.last.sections.single.askedChart,
          isNotNull,
        );
        expect(c.messages.last.headline, contains('circle chart'));
      },
    );

    test('bar wording opens the bar chart', () async {
      final c = AiChatController(_api(_Fake(answer())));
      await c.send('Show fee collection class-wise');
      await c.send('show it as a bar graph');
      expect(c.messages.last.sections.single.kind, ChartKind.bars);
    });
  });

  group('a chart of students after a list of names', () {
    final roster = {
      'success': true,
      'data': {
        'answer': {
          'headline': '3428 students.',
          'sections': [
            {
              'type': 'records',
              'title': 'Students',
              'items': [
                for (final n in ['A', 'B', 'C'])
                  {
                    'title': 'Student $n',
                    'lines': <String>[],
                    'meta': {'Enrollment no': 'PP$n', 'Roll no': '1'},
                  },
              ],
            },
            {
              'type': 'key_values',
              'title': 'Figures',
              'items': [
                {'label': 'Academic year', 'value': '2022'},
                {'label': 'Returned count', 'value': '50'},
                {'label': 'Limit', 'value': '50'},
              ],
            },
          ],
        },
      },
    };

    AiChatController chat(List<Map<String, String>> fields) => AiChatController(
      LegacyApi(
        Session(
          token: 't',
          userId: 7,
          subInstituteId: 3,
          clientId: 1,
          userProfileId: 1,
          userProfileName: 'Admin',
          name: 'A',
          email: 'a@x.test',
          schoolName: 'S',
          mobileSyear: '2025',
          raw: const {},
        ),
        client: _Routed({'/api/ai/ask': roster}, null, fields: fields),
      ),
    );

    test('the "Figures" block of lookup plumbing is hidden', () async {
      final c = chat([]);
      await c.send('How many students are there in total?');
      expect(c.messages.last.sections.map((s) => s.title), ['Students']);
    });

    test(
      'a chart asked for after a list of names asks the server for students in each class',
      () async {
        final fields = <Map<String, String>>[];
        final c = chat(fields);
        await c.send('How many students are there in total?');
        await c.send('show above data on circle chart');

        expect(
          fields.length,
          2,
          reason:
              'the server is asked again: there are no figures above to draw',
        );
        expect(
          fields.last['question'],
          'How many students are there in each class?',
        );
        // What the person typed stays on screen as theirs.
        expect(
          c.messages.where((m) => m.mine).last.text,
          'show above data on circle chart',
        );
      },
    );

    test('a question that is not a chart request is sent as typed', () async {
      final fields = <Map<String, String>>[];
      final c = chat(fields);
      await c.send('How many students are there in total?');
      await c.send('how many subjects on standard 6?');
      expect(fields.last['question'], 'how many subjects on standard 6?');
    });
  });

  group('which module a question is asked in', () {
    final reply = {
      'success': true,
      'data': {
        'answer': {'headline': 'ok'},
      },
    };

    Future<String?> moduleSentFor(String question) async {
      final fields = <Map<String, String>>[];
      final c = AiChatController(
        LegacyApi(
          Session(
            token: 't',
            userId: 7,
            subInstituteId: 3,
            clientId: 1,
            userProfileId: 1,
            userProfileName: 'Admin',
            name: 'A',
            email: 'a@x.test',
            schoolName: 'S',
            mobileSyear: '2025',
            raw: const {},
          ),
          client: _Routed({'/api/ai/ask': reply}, null, fields: fields),
        ),
        module: 'students',
      );
      await c.send(question);
      return fields.single['module'];
    }

    test('a question about students is asked in the Students module', () async {
      expect(
        await moduleSentFor('How many students are there in total?'),
        'students',
      );
      expect(
        await moduleSentFor('which children are absent today'),
        'students',
      );
    });

    test('a question about anything else is not forced into it', () async {
      expect(await moduleSentFor('how many subjects on standard 6?'), isNull);
      expect(await moduleSentFor('Show attendance summary for today'), isNull);
    });

    test(
      'a dead end at planning is explained in plain words, not as a trace line',
      () async {
        final c = AiChatController(
          LegacyApi(
            Session(
              token: 't',
              userId: 7,
              subInstituteId: 3,
              clientId: 1,
              userProfileId: 1,
              userProfileName: 'Admin',
              name: 'A',
              email: 'a@x.test',
              schoolName: 'S',
              mobileSyear: '2025',
              raw: const {},
            ),
            client: _Routed({
              '/api/ai/ask': {
                'success': true,
                'data': {
                  'answer': {
                    'headline': 'I could not answer that.',
                    'sections': [
                      {
                        'type': 'text',
                        'title': 'Where it stopped',
                        'body':
                            'Planning — The question was not scoped to a module and matched no registered intent.',
                      },
                    ],
                  },
                },
              },
            }, null),
          ),
        );
        await c.send('how many subjects on standard 6?');
        final s = c.messages.last.sections.single;
        expect(s.title, 'Not available yet');
        expect(s.body, isNot(contains('Planning')));
      },
    );
  });

  group('the chart widget', () {
    Widget host(Widget child) => MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

    testWidgets(
      'draws a circle with its legend, switches measure and switches to bars',
      (t) async {
        final spec = ChartSpec.fromSection(_classes())!;
        await t.pumpWidget(host(ChatChartBlock(spec: spec)));
        expect(find.text('Outstanding'), findsWidgets);
        expect(find.text('Class 6'), findsOneWidget);
        expect(find.text('total'), findsOneWidget);

        await t.tap(find.text('Students owing').last);
        await t.pump();
        expect(find.text('total'), findsOneWidget);

        await t.tap(find.byTooltip('Bar chart'));
        await t.pump();
        expect(find.text('total'), findsNothing);
        expect(find.text('Class 6'), findsOneWidget);
      },
    );

    testWidgets('a rate cannot be shown as a circle: it opens as bars', (
      t,
    ) async {
      final spec = ChartSpec(const [
        ChartMetric('Collection rate', '%', [
          ChartPoint('A', 1.5),
          ChartPoint('B', 2.5),
          ChartPoint('C', 3.5),
        ]),
      ]);
      await t.pumpWidget(
        host(ChatChartBlock(spec: spec, kind: ChartKind.donut)),
      );
      expect(find.text('total'), findsNothing);
      expect(find.text('3.5%'), findsOneWidget);
    });

    testWidgets('more than seven slices fold into Others', (t) async {
      final spec = ChartSpec([
        ChartMetric('Students', '', [
          for (var i = 0; i < 10; i++) ChartPoint('Class $i', 10.0 + i),
        ]),
      ]);
      await t.pumpWidget(
        host(ChatChartBlock(spec: spec, kind: ChartKind.donut)),
      );
      expect(find.textContaining('Others ('), findsOneWidget);
    });
  });
}

class _Routed extends http.BaseClient {
  _Routed(this.replies, this.paths, {this.fields});
  final Map<String, Object> replies;
  final List<String>? paths;

  /// The form fields of each request, in order.
  final List<Map<String, String>>? fields;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    paths?.add(request.url.path);
    if (request is http.MultipartRequest) fields?.add(request.fields);
    final reply =
        replies[request.url.path] ?? {'status': '0', 'message': 'no route'};
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(reply))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}
