import 'package:flutter_test/flutter_test.dart';
import 'package:new_mobile_lms_k12/core/feed.dart';
import 'package:new_mobile_lms_k12/ui/home_page.dart' show orderQuickActions;

FeedItem _item(String label, String screen) =>
    FeedItem(label: label, iconUrl: '', api: '', apiParam: '', screenName: screen, renderType: 'native', webUrl: '');

void main() {
  group('quick actions order', () {
    final items = [
      _item('Student Profiles', 't_student_profile'),
      _item('Staff Profiles', 't_teacher_profile'),
      _item('Discipline', 't_disclipline'),
      _item('Collect Fees', 't_feescollect'),
      _item('Approve Leave', 't_approve_leave'),
    ];

    test('with no preference the menu order is kept', () {
      expect(orderQuickActions(items, const []).map((i) => i.label), items.map((i) => i.label));
    });

    test('the role\'s named screens come first, in the order named, then the rest in menu order', () {
      final out = orderQuickActions(items, const ['t_feescollect', 't_approve_leave', 't_student_profile']);
      expect(out.map((i) => i.screenName).take(3), ['t_feescollect', 't_approve_leave', 't_student_profile']);
      expect(out.map((i) => i.screenName).skip(3), ['t_teacher_profile', 't_disclipline']);
      expect(out.length, items.length);
    });

    test('a named screen the role does not have is ignored', () {
      final out = orderQuickActions(items, const ['t_missing', 't_feescollect']);
      expect(out.first.screenName, 't_feescollect');
      expect(out.length, items.length);
    });
  });

  group('web menus that share a section name with the native ones', () {
    test('join that section instead of making a second one', () {
      final base = [
        FeedSection(title: 'Fees', colorHex: '', backgroundImage: '', menuType: 'Grid', items: [_item('Collect Fees', 't_feescollect')]),
      ];
      final merged = FeedRepository.mergeRoleMenu(base, {
        'tree': [
          {
            'title': 'Institute ERP',
            'children': [
              {
                'title': 'Fees',
                'children': [
                  {'title': 'Online Fees Collect', 'link': 'fees/online_fees_collect', 'path': '', 'mobile_enabled': true, 'children': []},
                ],
              },
            ],
          },
        ],
      });
      expect(merged.where((s) => s.title == 'Fees').length, 1);
      expect(merged.first.items.map((i) => i.label), ['Collect Fees', 'Online Fees Collect']);
    });
  });
}
