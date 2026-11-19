import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/zxzx_consult.dart';

void main() {
  group('zxzxExtractRows：多种响应包裹都能提出业务行', () {
    test('移动端 {items, total} 形态', () {
      final rows = zxzxExtractRows({
        'items': [
          {'WID': '1', 'ZXBT': '问题一'},
          {'WID': '2', 'ZXBT': '问题二'},
        ],
        'total': 21,
      });
      expect(rows, hasLength(2));
      expect(zxzxExtractTotal({'items': [], 'total': 21}, 0), 21);
    });

    test('emap {datas: {rows, total}} 形态', () {
      final payload = {
        'status': 'success',
        'datas': {
          'rows': [
            {'WID': '1', 'ZXBT': '问题一'},
          ],
          'total': 100,
        },
      };
      expect(zxzxExtractRows(payload), hasLength(1));
      expect(zxzxExtractTotal(payload, 0), 100);
    });

    test('emap {datas: {<模型>: {rows, total}}} 形态', () {
      final payload = {
        'datas': {
          'T_IT_ZXZX_WT_QUERY': {
            'rows': [
              {'WID': '1'},
            ],
            'total': 5,
          },
        },
      };
      expect(zxzxExtractRows(payload), hasLength(1));
      expect(zxzxExtractTotal(payload, 0), 5);
    });

    test('外层包裹对象本身不算业务行；非结构化输入返回空', () {
      expect(
        zxzxExtractRows({
          'status': 'success',
          'datas': {'rows': []},
        }),
        isEmpty,
      );
      expect(zxzxExtractRows(null), isEmpty);
      expect(zxzxExtractRows('error page'), isEmpty);
      expect(zxzxExtractTotal(null, 7), 7);
    });
  });

  group('ZxzxConsultItem', () {
    test('字段解析沿用学校接口的拼音缩写', () {
      final item = ZxzxConsultItem.fromJson({
        'WID': '42',
        'ZXBT': '校园网怎么连',
        'WT': '宿舍区连不上校园网',
        'TWRXM': '张三',
        'TWSJ': '2026-10-31 21:05:00.0',
        'ZT': '已回复',
        'ZXQMC': '信息化建设与管理处',
        'ZXQID': '19',
        'ZXLXMC': '咨询',
        'HF': '请查看设置里的校园网指南',
        'HFRXM': '信息办',
        'HFSJ': '2026-11-01 09:30:00.0',
        'TP': 'token123',
      });
      expect(item.wid, '42');
      expect(item.title, '校园网怎么连');
      expect(item.content, '宿舍区连不上校园网');
      expect(item.asker, '张三');
      expect(item.displayTime, '2026/10/31 21:05');
      expect(item.replied, isTrue);
      expect(item.stateLabel, '已回复');
      expect(item.zoneName, '信息化建设与管理处');
      expect(item.zoneId, '19');
      expect(item.typeName, '咨询');
      expect(item.replyContent, '请查看设置里的校园网指南');
      expect(item.replier, '信息办');
      expect(item.displayReplyTime, '2026/11/01 09:30');
      expect(item.imageToken, 'token123');
    });

    group('署名不再显示成「学号（学号）」', () {
      // 真实反馈：不少记录显示成「20220101（20220101）」。
      // 原因是提问人姓名的候选字段里塞了 `TWR`（学号），姓名缺失时兜底成学号，
      // 界面再拼一次学号就成了两个一样的值。
      test('姓名缺失时不再把学号当成姓名', () {
        final item = ZxzxConsultItem.fromJson({
          'WID': '9',
          'ZXBT': '食堂卫生',
          'TWRXM': null,
          'TWR': '20220101',
        });
        expect(item.asker, isEmpty);
        expect(item.askerId, '20220101');
        // 只显示一次学号，而不是「20220101（20220101）」。
        expect(item.displayAsker, '20220101');
      });

      test('姓名正常时仍是「姓名（学号）」', () {
        final item = ZxzxConsultItem.fromJson({
          'WID': '9',
          'ZXBT': '食堂卫生',
          'TWRXM': '李四',
          'TWR': '20220102',
        });
        expect(item.displayAsker, '李四（20220102）');
      });

      test('姓名与学号同值时去重，姓名与学号都空时返回空串', () {
        final duplicated = ZxzxConsultItem.fromJson({
          'WID': '9',
          'ZXBT': '食堂卫生',
          'TWRXM': '20220103',
          'TWR': '20220103',
        });
        expect(duplicated.displayAsker, '20220103');

        final empty = ZxzxConsultItem.fromJson({'WID': '9', 'ZXBT': '食堂卫生'});
        expect(empty.displayAsker, isEmpty);
      });

      test('回复人那边同一套规则', () {
        final reply = ZxzxReply.fromJson({
          'HFRXM': null,
          'HFR': '22011044',
          'HFSJ': '2026-11-01 09:30:00.0',
          'HF': '已处理',
        });
        expect(reply.replier, isEmpty);
        expect(reply.displayReplier, '22011044');

        final duplicated = ZxzxReply.fromJson({
          'HFRXM': '22011044',
          'HFR': '22011044',
        });
        expect(duplicated.displayReplier, '22011044');
      });
    });

    test('数字状态字段不可信，以回复内容判断是否已回复', () {
      final item = ZxzxConsultItem.fromJson({
        'WID': '1',
        'ZXBT': '标题',
        'ZT': '1',
      });
      expect(item.replied, isFalse);
      expect(item.stateLabel, '待回复');

      final replied = ZxzxConsultItem.fromJson({
        'WID': '2',
        'ZXBT': '标题',
        'ZT': '1',
        'HF': '已答复',
      });
      expect(replied.replied, isTrue);
      expect(replied.stateLabel, '已回复');
    });

    test('待回复文案与空图片令牌', () {
      expect(
        ZxzxConsultItem.fromJson({
          'WID': '1',
          'ZXBT': 'a',
          'ZT': '待回复',
        }).replied,
        isFalse,
      );
      expect(
        ZxzxConsultItem.fromJson({
          'WID': '1',
          'ZXBT': 'a',
          'TP': '',
        }).imageToken,
        isNull,
      );
    });

    test('listFromResponse 跳过没有标题 / 问题的行', () {
      final items = ZxzxConsultItem.listFromResponse({
        'datas': {
          'rows': [
            {'WID': '1', 'ZXBT': '问题一'},
            {'WID': '2', 'HF': '只有回复的行不是咨询'},
            {'WID': '1', 'ZXBT': '重复行'},
          ],
        },
      });
      expect(items, hasLength(1));
      expect(items.first.wid, '1');
    });
  });

  group('ZxzxConsultDetail.fromPayload', () {
    test('本体 + 独立回复行的形态', () {
      final detail = ZxzxConsultDetail.fromPayload({
        'datas': {
          'rows': [
            {'WID': '42', 'ZXBT': '校园网怎么连', 'WT': '连不上', 'TWRXM': '张三'},
            {'HF': '请重置密码', 'HFRXM': '信息办', 'HFSJ': '2026-11-01 09:30:00'},
            {'HF': '仍有问题请来电', 'HFRXM': '信息办', 'HFSJ': '2026-11-02 10:00:00'},
          ],
        },
      });
      expect(detail, isNotNull);
      expect(detail!.item.wid, '42');
      expect(detail.item.title, '校园网怎么连');
      expect(detail.replies, hasLength(2));
      expect(detail.replies.first.replier, '信息办');
    });

    test('本体自带 HF（列表行式最新回复）也补成回复', () {
      final detail = ZxzxConsultDetail.fromPayload({
        'WID': '7',
        'ZXBT': '标题',
        'WT': '内容',
        'HF': '答复内容',
        'HFRXM': '教务处',
        'HFSJ': '2026-11-01 08:00:00.0',
      });
      expect(detail, isNotNull);
      expect(detail!.replies, hasLength(1));
      expect(detail.replies.first.content, '答复内容');
      expect(detail.replies.first.displayTime, '2026/11/01 08:00');
    });

    test('嵌套对象里的回复列表也能识别', () {
      final detail = ZxzxConsultDetail.fromPayload({
        'datas': {
          'consult': {'WID': '9', 'ZXBT': '标题', 'WT': '内容'},
          'replies': [
            {'HF': '回复一', 'HFRXM': '部门'},
          ],
        },
      });
      expect(detail, isNotNull);
      expect(detail!.item.wid, '9');
      expect(detail.replies, hasLength(1));
    });

    test('识别不出记录时返回 null', () {
      expect(ZxzxConsultDetail.fromPayload(null), isNull);
      expect(ZxzxConsultDetail.fromPayload({'status': 'success'}), isNull);
    });
  });

  group('咨询区与类型字典', () {
    test('咨询区解析、去重并跳过缺字段行', () {
      final zones = ZxzxZone.listFromResponse({
        'datas': {
          'rows': [
            {'WID': '19', 'ZXQMC': '信息化建设与管理处'},
            {'WID': '19', 'ZXQMC': '重复'},
            {'ZXQMC': '没有 wid'},
            {'WID': '20', 'ZXQMC': '教务处'},
          ],
        },
      });
      expect(zones.map((zone) => zone.name).toList(), ['信息化建设与管理处', '教务处']);
    });

    test('类型解析', () {
      final types = ZxzxConsultType.listFromResponse({
        'datas': {
          'rows': [
            {'WID': 'ac45', 'ZXLXMC': '咨询'},
            {'WID': 'be67', 'ZXLB': '投诉'},
            {'WID': 'be67', 'ZXLXMC': '重复'},
          ],
        },
      });
      expect(types.map((type) => type.name).toList(), ['咨询', '投诉']);
      expect(types.last.wid, 'be67');
      expect(types.last.isComplaint, isTrue);
      expect(types.first.isComplaint, isFalse);
    });
  });

  group('PC 端回复字段', () {
    test('HFFINAL / HFRXMFINAL / HFSJFINAL 被解析成回复', () {
      final item = ZxzxConsultItem.fromJson({
        'WID': 'pc-1',
        'ZXBT': '二运操场办运动会扰民',
        'WT': '周六早上七点就办运动会，影响睡眠。',
        'HFFINAL': '同学你好，活动问题可咨询体育部。',
        'HFRXMFINAL': '陈老师',
        'HFRFINAL': '22021155',
        'HFSJFINAL': '2026-10-31 08:26:28',
        'ZT': '1',
      });

      expect(item.replyContent, '同学你好，活动问题可咨询体育部。');
      expect(item.replier, '陈老师');
      expect(item.replierId, '22021155');
      expect(item.repliedAt, '2026-10-31 08:26:28');
      expect(item.replied, isTrue);
    });

    test('最终回复是空壳 HTML 时取首回复 HFONE 的正文（真实记录形态）', () {
      // 2026-11-04 浏览器抓包：基建处那条 HFFINAL="<p><br></p>"（空壳），
      // 真正的答复在 HFONE 里，回复人/时间也只在 HFRXM/HFSJ 上。
      final item = ZxzxConsultItem.fromJson({
        'WID': 'bad8040a',
        'ZXBT': '第二教学楼104教室墙面开裂',
        'WT': '第二教学楼104教室墙面有开裂',
        'ZT': '1',
        'HFFINAL': '<p><br></p>',
        'HFFINALSTR': '<p><br></p>',
        'HFONE':
            '<span style="color:#333">同学您好！你反映的情况已核实，'
            '学校已计划对第二教学楼进行维修</span>',
        'HFSJFINAL': null,
        'HFRXMFINAL': null,
        'HFRXM': '夏阳',
        // 最终回复字段缺失时，工号只在 HFR 上；它不是姓名，不能混进 replier。
        'HFRFINAL': null,
        'HFR': '22011044',
        'HFSJ': '2026-05-14 19:46:21',
        'ZXQMC': '基建处',
      });

      expect(item.replyContent, '同学您好！你反映的情况已核实，学校已计划对第二教学楼进行维修');
      expect(item.replier, '夏阳');
      expect(item.replierId, '22011044');
      expect(item.displayReplyTime, '2026/05/14 19:46');
      expect(item.replied, isTrue);
    });

    test('HFONESTR 的 HTML 会被清洗', () {
      final reply = ZxzxReply.fromJson({
        'HFONESTR': '<p>你好<br>请到体育部咨询</p>',
        'HFRXM': '陈老师',
      });

      expect(reply.content, '你好\n请到体育部咨询');
      expect(reply.content, isNot(contains('<')));
    });

    test('移动端详情只给 HF=null 时不算已有回复正文', () {
      final item = ZxzxConsultItem.fromJson({
        'WID': 'api-1',
        'ZXBT': '选修课能退吗',
        'WT': '报的两节选修课其中一节还能退吗',
        'HF': null,
        'HFRXM': '教务处',
      });

      expect(item.replyContent, isEmpty);
    });

    test('提问人姓名与学号分开解析', () {
      final item = ZxzxConsultItem.fromJson({
        'WID': 'x',
        'ZXBT': '二运操场扰民',
        'WT': '周六早上七点办运动会',
        'TWRXM': '周同学',
        'TWR': '923103860224',
      });

      expect(item.asker, '周同学');
      expect(item.askerId, '923103860224');
    });

    test('字符串形式的 total 也能解析，否则永远翻不动页', () {
      // PC 端返回 {"total":"21708","list":[...]}，total 是字符串。
      final payload = {
        'total': '21708',
        'list': [
          {'WID': '1', 'ZXBT': '标题一', 'WT': '问题一'},
        ],
      };

      expect(zxzxExtractTotal(payload, 0), 21708);
      expect(ZxzxConsultItem.listFromResponse(payload).length, 1);
    });

    test('署名：标题行部门，署名行姓名（工号）', () {
      final withZone = ZxzxReply.fromJson({
        'HFFINAL': '已处理',
        'HFRXMFINAL': '陈老师',
        'HFRFINAL': '22021155',
        'ZXQMC': '教务处',
      });
      expect(withZone.displayAuthor, '教务处');
      expect(withZone.displayReplier, '陈老师（22021155）');

      final nameOnly = ZxzxReply.fromJson({
        'HFFINAL': '已处理',
        'HFRXM': '陈老师',
        'HFR': '22021155',
      });
      expect(nameOnly.displayAuthor, '陈老师');
      expect(nameOnly.displayReplier, '陈老师（22021155）');

      final neither = ZxzxReply.fromJson({'HFFINAL': '已处理'});
      expect(neither.displayAuthor, '部门回复');
      expect(neither.displayReplier, isEmpty);
    });

    test('只有工号时不会把工号显示成姓名', () {
      final item = ZxzxConsultItem.fromJson({
        'WID': 'id-only',
        'ZXBT': '标题',
        'HFRXMFINAL': null,
        'HFRXM': null,
        'HFRFINAL': null,
        'HFR': '22021155',
      });
      expect(item.replier, isEmpty);
      expect(item.replierId, '22021155');
      expect(item.replied, isTrue);
    });
  });

  group('时间展示格式', () {
    ZxzxConsultItem withAskedAt(String value) =>
        ZxzxConsultItem.fromJson({'WID': 't', 'ZXBT': '标题', 'TWSJ': value});

    test('统一排成 yyyy/MM/dd HH:mm', () {
      // 学校接口实际出现过的几种形态。
      const cases = {
        '2026-11-04 09:12:33': '2026/11/04 09:12',
        '2026-11-04 09:12:33.0': '2026/11/04 09:12',
        '2026-11-04T09:12:33': '2026/11/04 09:12',
        '2026/11/04 09:12': '2026/11/04 09:12',
        '2026-11-04': '2026/11/04',
      };
      cases.forEach((raw, expected) {
        expect(withAskedAt(raw).displayTime, expected, reason: raw);
      });
    });

    test('缺位补零，单数字月日与小时也补齐', () {
      expect(withAskedAt('2026-1-4 9:05:00').displayTime, '2026/01/04 09:05');
    });

    test('认不出的形态退回原文，不吞掉时间', () {
      expect(withAskedAt('昨晚 21:05').displayTime, '昨晚 21:05');
      expect(withAskedAt('').displayTime, isEmpty);
    });
  });
}
