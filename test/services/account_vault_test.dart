import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/saved_account.dart';
import 'package:njust_schedule/services/account_vault.dart';
import 'package:njust_schedule/services/credential_obfuscation.dart';

/// 造一条账号记录；时间用固定偏移，避免测试里出现真实时钟。
SavedAccount account(
  String id, {
  String password = 'pw',
  bool graduate = false,
  String name = '',
  int savedDay = 1,
  int? usedDay,
}) {
  return SavedAccount(
    studentId: id,
    passwordToken: password.isEmpty ? '' : obfuscateCredential(password),
    isGraduateAccount: graduate,
    savedAt: DateTime(2026, 1, savedDay),
    lastUsedAt: usedDay == null ? null : DateTime(2026, 1, usedDay),
    name: name,
  );
}

void main() {
  group('AccountVaultState.upsert', () {
    test('新学号追加，并把当前账号置顶', () {
      final state = AccountVaultState.empty
          .upsert(account('1', name: '甲'))
          .upsert(account('2', name: '乙'));
      expect(state.accounts.length, 2);
      expect(state.activeStudentId, '2');
      expect(state.sorted.first.studentId, '2');
    });

    test('同学号再次登录不产生重复，密码与姓名取新值，savedAt 保留最早', () {
      final first = account('1', password: 'old', name: '旧名', savedDay: 1);
      final state = AccountVaultState.empty.upsert(first);
      final again = AccountVaultState(
        accounts: state.accounts,
        activeStudentId: state.activeStudentId,
      ).upsert(account('1', password: 'new', name: '新名', savedDay: 5));
      expect(again.accounts.length, 1);
      expect(again.accounts.single.password, 'new');
      expect(again.accounts.single.name, '新名');
      expect(again.accounts.single.savedAt, DateTime(2026, 1, 1));
    });

    test('新记录没有密码时不覆盖已有密码', () {
      final state = AccountVaultState.empty.upsert(
        account('1', password: 'pw'),
      );
      final next = AccountVaultState(
        accounts: state.accounts,
        activeStudentId: state.activeStudentId,
      ).upsert(account('1', password: ''), makeActive: false);
      expect(next.accounts.single.hasPassword, isTrue);
      expect(next.accounts.single.password, 'pw');
    });

    test('姓名取新值时忽略空白的新姓名', () {
      final state = AccountVaultState.empty.upsert(account('1', name: '张三'));
      final next = AccountVaultState(
        accounts: state.accounts,
        activeStudentId: state.activeStudentId,
      ).upsert(account('1', name: '   '));
      expect(next.accounts.single.name, '张三');
    });

    test('超出上限时丢掉最久没用的账号，不挤掉当前账号', () {
      var state = AccountVaultState.empty;
      for (var i = 1; i <= maxSavedAccounts; i++) {
        state = state.upsert(account('$i', usedDay: i));
      }
      expect(state.accounts.length, maxSavedAccounts);
      // 第 1 条最久没用，会被第 9 条顶掉。
      state = state.upsert(account('9', usedDay: 9));
      expect(state.accounts.length, maxSavedAccounts);
      expect(state.find('1'), isNull);
      expect(state.find('9'), isNotNull);
      expect(state.activeStudentId, '9');
    });

    test('当前账号本身最久没用时，挤掉的是别人', () {
      var state = AccountVaultState.empty;
      for (var i = 1; i <= maxSavedAccounts; i++) {
        state = state.upsert(account('$i', usedDay: i), makeActive: i == 1);
      }
      expect(state.activeStudentId, '1');
      // 新账号不设为当前（登录失败、只登记信息）：当前账号必须留住，
      // 于是被挤掉的是最久没用的非当前账号。
      state = state.upsert(account('9', usedDay: 9), makeActive: false);
      expect(state.find('1'), isNotNull);
      expect(state.find('2'), isNull);
      expect(state.activeStudentId, '1');
    });

    test('新增并设为当前时，当前标记跟着新账号走', () {
      var state = AccountVaultState.empty;
      for (var i = 1; i <= maxSavedAccounts; i++) {
        state = state.upsert(account('$i', usedDay: i), makeActive: i == 1);
      }
      state = state.upsert(account('9', usedDay: 9));
      // 换到新账号之后，原来的当前账号已经不再是当前，按「最久没用」淘汰。
      expect(state.activeStudentId, '9');
      expect(state.find('9'), isNotNull);
      expect(state.find('1'), isNull);
    });
  });

  group('AccountVaultState 增删与当前标记', () {
    test('withActive 目标不在列表时原样返回', () {
      final state = AccountVaultState.empty.upsert(account('1'));
      expect(state.withActive('2').activeStudentId, '1');
      expect(state.withActive(null).activeStudentId, isNull);
      // 清掉当前标记后记录仍在。
      expect(state.withActive(null).accounts.length, 1);
    });

    test('without 移除当前账号时把当前标记一起清掉', () {
      final state = AccountVaultState.empty.upsert(account('1'));
      final next = state.without('1');
      expect(next.accounts, isEmpty);
      expect(next.activeStudentId, isNull);
      expect(next.isEmpty, isTrue);
    });

    test('without 移除别的账号不影响当前账号', () {
      final state = AccountVaultState.empty
          .upsert(account('1'))
          .upsert(account('2'));
      final next = state.without('1');
      expect(next.activeStudentId, '2');
      expect(next.find('1'), isNull);
    });

    test('withName 只改姓名，不改当前标记', () {
      final state = AccountVaultState.empty
          .upsert(account('1'))
          .upsert(account('2'));
      final next = state.withName('1', '张三');
      expect(next.find('1')!.name, '张三');
      expect(next.activeStudentId, '2');
      // 没有这条记录时原样返回。
      expect(next.withName('9', '李四').find('9'), isNull);
    });
  });

  group('AccountVaultState.sorted', () {
    test('当前账号置顶，其余按最近使用倒序，没有则用保存时间', () {
      final state = AccountVaultState(
        accounts: [
          account('1', savedDay: 3),
          account('2', savedDay: 1, usedDay: 2),
          account('3', savedDay: 2, usedDay: 4),
        ],
        activeStudentId: '1',
      );
      expect(state.sorted.map((a) => a.studentId).toList(), ['1', '3', '2']);
    });

    test('时间完全相同时按学号升序，保证顺序稳定', () {
      final state = AccountVaultState(
        accounts: [account('202'), account('201')],
        activeStudentId: null,
      );
      expect(state.sorted.map((a) => a.studentId).toList(), ['201', '202']);
    });
  });

  group('AccountVaultState 编解码', () {
    test('编码后可无损还原账号、姓名、时间与当前标记', () {
      final state = AccountVaultState.empty
          .upsert(account('1', name: '张三', usedDay: 2))
          .upsert(account('2', graduate: true, name: '李四'));
      final restored = AccountVaultState.decode(state.encode());
      expect(restored.activeStudentId, '2');
      expect(restored.accounts.length, 2);
      expect(restored.find('1')!.name, '张三');
      expect(restored.find('1')!.password, 'pw');
      expect(restored.find('1')!.lastUsedAt, DateTime(2026, 1, 2));
      expect(restored.find('2')!.isGraduateAccount, isTrue);
      expect(restored.find('2')!.savedAt, DateTime(2026, 1, 1));
    });

    test('空串、非法 JSON、结构不对都当作没有存档', () {
      expect(AccountVaultState.decode(null), AccountVaultState.empty);
      expect(AccountVaultState.decode('   '), AccountVaultState.empty);
      expect(AccountVaultState.decode('{'), AccountVaultState.empty);
      expect(AccountVaultState.decode('[]'), AccountVaultState.empty);
      expect(
        AccountVaultState.decode('{"accounts":{}}'),
        AccountVaultState.empty,
      );
    });

    test('单条损坏只丢那一条，其余照常还原', () {
      const raw =
          '{"v":1,"active":"1","accounts":['
          '{"studentId":"1","password":"x","graduate":false,"savedAt":1000},'
          '{"password":"x","savedAt":1000},'
          '{"studentId":"2","savedAt":0},'
          '{"studentId":"3","password":"y","graduate":false,"savedAt":2000}'
          ']}';
      final state = AccountVaultState.decode(raw);
      expect(state.accounts.map((a) => a.studentId).toList(), ['1', '3']);
      expect(state.activeStudentId, '1');
    });

    test('重复学号只保留第一条', () {
      const raw =
          '{"v":1,"accounts":['
          '{"studentId":"1","password":"a","savedAt":1000},'
          '{"studentId":"1","password":"b","savedAt":2000}'
          ']}';
      final state = AccountVaultState.decode(raw);
      expect(state.accounts.length, 1);
      expect(state.accounts.single.password, 'a');
    });

    test('当前标记指向不存在的账号时置空', () {
      const raw =
          '{"v":1,"active":"9","accounts":['
          '{"studentId":"1","password":"a","savedAt":1000}'
          ']}';
      expect(AccountVaultState.decode(raw).activeStudentId, isNull);
    });
  });

  group('SavedAccount', () {
    test('没有姓名时用学号当标题，类型标签随学号段变化', () {
      final under = account('922106840101');
      expect(under.displayName, '922106840101');
      expect(under.accountTypeLabel, '本科生');
      expect(account('1', graduate: true).accountTypeLabel, '研究生');
      expect(account('1', name: ' 张三 ').displayName, '张三');
    });

    test('姓名清洗：去掉教务原文末尾附带的学号', () {
      const id = '923106840101';
      expect(savedAccountNameOf('张三（$id）', id), '张三');
      expect(savedAccountNameOf('张三($id)', id), '张三');
      expect(savedAccountNameOf(' 张三 （$id） ', id), '张三');
      expect(savedAccountNameOf(id, id), '');
      expect(savedAccountNameOf('未知', id), '');
      expect(savedAccountNameOf('张三', id), '张三');
      expect(
        account('923106840101', name: '张三（923106840101）').displayName,
        '张三',
      );
    });

    test('历史存档里的「姓名（学号）」在读取时清成姓名', () {
      final state = AccountVaultState.decode(
        '{"v":1,"accounts":[{"studentId":"923106840101","password":"x",'
        '"savedAt":1000,"name":"张三（923106840101）"}]}',
      );
      expect(state.accounts.single.name, '张三');
      expect(state.accounts.single.displayName, '张三');
    });

    test('withName 写入纯姓名', () {
      final state = AccountVaultState.empty.upsert(account('923106840101'));
      final named = state.withName('923106840101', '张三（923106840101）');
      expect(named.accounts.single.name, '张三');
    });

    test('密码为空或解不出来时 hasPassword 为假', () {
      expect(account('1', password: '').hasPassword, isFalse);
      final broken = SavedAccount(
        studentId: '1',
        passwordToken: 'njs1.%%%broken%%%',
        isGraduateAccount: false,
        savedAt: DateTime(2026, 1, 1),
      );
      expect(broken.password, '');
      expect(broken.hasPassword, isFalse);
    });
  });
}
