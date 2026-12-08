import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/mentor_roster.dart';
import 'package:njust_schedule/services/mentor_roster_service.dart';

/// 夹具取自 `gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106` 的真实响应
/// （`test/fixtures/mentor_roster_page.html`），已把每个单元格的导师链接截到
/// 6 个，行结构、rowspan、博导/硕导分段与原文一致。
String _rosterHtml() =>
    File('test/fixtures/mentor_roster_page.html').readAsStringSync();

/// 夹具取自真实导师档案页 `open/TutorInfo.aspx`（陈强，计算机学院）。
String _profileHtml() =>
    File('test/fixtures/mentor_profile_page.html').readAsStringSync();

const _pageUrl = 'https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106';

/// 固定的存档时间戳：解析本身不读时钟，时间由调用方给出。
final DateTime _stamp = DateTime.utc(2026, 12, 8, 9, 30);

void main() {
  const service = MentorRosterService();

  group('parseRoster', () {
    test('按学科分组，院系从 rowspan 继承', () {
      final disciplines = service.parseRoster(
        _rosterHtml(),
        pageUrl: Uri.parse(_pageUrl),
      );

      expect(
        disciplines.map((d) => d.discipline).toList(),
        ['0811 控制科学与工程', '0812 计算机科学与技术', '0831 生物医学工程', '0835 软件工程'],
      );
      expect(
        disciplines.every((d) => d.department == '计算机科学与工程学院'),
        isTrue,
      );
    });

    test('博导与硕导按「博导：」「硕导：」分段归属', () {
      final disciplines = service.parseRoster(
        _rosterHtml(),
        pageUrl: Uri.parse(_pageUrl),
      );

      final control = disciplines.first;
      expect(control.doctoral.map((s) => s.name), [
        '陈强',
        '刘永',
        '潘德炉*',
        '任明武',
        '孙怀江',
        '孙权森',
      ]);
      expect(control.master, isEmpty);

      final biomedical = disciplines[2];
      expect(biomedical.master.map((s) => s.name), ['陈强', '陆建峰', '於东军']);
      expect(biomedical.doctoral, isEmpty);
    });

    test('详情链接补成绝对地址', () {
      final disciplines = service.parseRoster(
        _rosterHtml(),
        pageUrl: Uri.parse(_pageUrl),
      );

      final url = disciplines.first.doctoral.first.url;
      expect(url, startsWith('https://gsmis.njust.edu.cn/open/TutorInfo.aspx?'));
      expect(url, contains('dsbh='));
      expect(url, contains('yxsh='));
    });

    test('表头行不会被当成学科', () {
      final disciplines = service.parseRoster(
        _rosterHtml(),
        pageUrl: Uri.parse(_pageUrl),
      );

      expect(
        disciplines.any(
          (d) => d.discipline.contains('导师名单') || d.discipline.contains('院系'),
        ),
        isFalse,
      );
    });

    test('页面没有名单表格时抛 MentorParseException', () {
      expect(
        () => service.parseRoster(
          '<html><body><p>拦截页</p></body></html>',
          pageUrl: Uri.parse(_pageUrl),
        ),
        throwsA(isA<MentorParseException>()),
      );
    });

    test('表格存在但没有导师链接时抛 MentorParseException', () {
      expect(
        () => service.parseRoster(
          '<html><body><table><tr><td>院系名称</td><td>一级学科名称</td>'
          '<td>导师名单</td></tr></table></body></html>',
          pageUrl: Uri.parse(_pageUrl),
        ),
        throwsA(isA<MentorParseException>()),
      );
    });
  });

  group('parseProfile', () {
    test('姓名与各组键值按页面顺序取出', () {
      final profile = service.parseProfile(_profileHtml(), fetchedAt: _stamp);

      expect(profile.name, '陈强');
      expect(profile.sections, hasLength(4));

      final basics = profile.sections.first.fields;
      expect(basics.first.label, '姓 名');
      expect(basics.first.value, '陈强');
      expect(
        basics.any((f) => f.label == '技术职称' && f.value == '教授'),
        isTrue,
      );
      expect(
        basics.any((f) => f.label == 'Email' && f.value == 'chen2qiang@njust.edu.cn'),
        isTrue,
      );
    });

    test('小节标题取自表格前的加粗小标题', () {
      final profile = service.parseProfile(_profileHtml(), fetchedAt: _stamp);

      expect(profile.sections[1].caption, '指导学科');
      expect(
        profile.sections[1].fields
            .firstWhere((f) => f.label == '学科专业(主)')
            .value,
        contains('模式识别与智能系统'),
      );
    });

    test('研究方向可单独取出', () {
      final profile = service.parseProfile(_profileHtml(), fetchedAt: _stamp);

      expect(profile.researchAreas, isNotNull);
      expect(profile.researchAreas, startsWith('图像处理和分析'));
    });

    test('解析不出字段时抛 MentorParseException', () {
      expect(
        () => service.parseProfile('<html><body><p>空的</p></body></html>', fetchedAt: _stamp),
        throwsA(isA<MentorParseException>()),
      );
    });
  });

  group('存档序列化', () {
    test('名单往返后内容一致', () {
      final roster = MentorRoster(
        disciplines: const [
          MentorDiscipline(
            department: '计算机科学与工程学院',
            discipline: '0811 控制科学与工程',
            supervisors: [
              MentorRef(name: '甲', url: 'https://gsmis/a', isDoctoral: true),
              MentorRef(name: '乙', url: 'https://gsmis/b', isDoctoral: false),
            ],
          ),
        ],
        fetchedAt: DateTime.parse('2026-12-01T10:00:00'),
      );

      final restored = MentorRoster.fromJson(roster.toJson());

      expect(restored, isNotNull);
      expect(restored!.department, '计算机科学与工程学院');
      expect(restored.disciplines.single.supervisors, roster.disciplines.single.supervisors);
      expect(restored.supervisorCount, 2);
      expect(restored.fetchedAt, roster.fetchedAt);
    });

    test('没有导师的学科视为无效，整个存档返回 null', () {
      expect(
        MentorRoster.fromJson({
          'fetchedAt': '2026-12-01T10:00:00',
          'disciplines': [
            {
              'department': '计算机科学与工程学院',
              'discipline': '0811 控制科学与工程',
              'supervisors': <Object>[],
            },
          ],
        }),
        isNull,
      );
    });
  });
}
