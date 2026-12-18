import '../models/agenda_entry.dart';

/// 自然语言快速创建解析后的结果。
class AgendaQuickParseResult {
  const AgendaQuickParseResult({
    required this.title,
    required this.kind,
    required this.date,
    required this.startMinute,
    required this.endMinute,
    required this.allDay,
    required this.location,
    required this.matchedTime,
    required this.matchedDate,
  });

  final String title;
  final AgendaEntryKind kind;
  final DateTime date;

  /// 日程开始时刻 / 待办截止时刻；全天日程与无时刻待办为 null。
  final int? startMinute;

  /// 日程结束时刻；待办为 null。跨零点时允许超过 1440。
  final int? endMinute;

  final bool allDay;
  final String location;

  /// 输入里是否写了明确时刻，界面据此决定显示「全天」还是「当天」。
  final bool matchedTime;

  /// 输入里是否写了日期；没写时调用方可在自己的上下文里补默认日期。
  final bool matchedDate;

  bool get isTodo => kind == AgendaEntryKind.todo;

  AgendaQuickParseResult withDate(DateTime date) {
    return AgendaQuickParseResult(
      title: title,
      kind: kind,
      date: date,
      startMinute: startMinute,
      endMinute: endMinute,
      allDay: allDay,
      location: location,
      matchedTime: matchedTime,
      matchedDate: matchedDate,
    );
  }
}

/// 轻量的中文日程速记解析器。
///
/// 支持示例：
/// - `明天下午3点开会`
/// - `周五 14:30-16:00 组会 @图书馆302`
/// - `12月20日 9点半 交作业`（加「待办」前缀则创建待办）
/// - `下周一 上午10点到11点半 项目讨论`
/// - `后天全天 社团招新`
///
/// 纯函数、不依赖 Flutter，也不访问当前时间以外的状态，便于单测与预览复用。
class AgendaNaturalLanguageParser {
  const AgendaNaturalLanguageParser();

  static final RegExp _todoPrefix = RegExp(
    r'^(?:待办|任务|todo|task)\s*[:：]?\s*',
    caseSensitive: false,
  );
  static final RegExp _remindPrefix = RegExp(r'^提醒我?\s*[:：]?\s*');
  static final RegExp _eventPrefix = RegExp(r'^(?:新建)?(?:日程|事件)\s*[:：]?\s*');
  static final RegExp _clockPattern = RegExp(
    r'(凌晨|早上|早晨|上午|中午|下午|傍晚|晚上|夜里)?\s*'
    r'((?:\d{1,2}:\d{2})|'
    r'(?:(?:\d{1,2}|[零〇一二两三四五六七八九十]{1,3})点'
    r'(?:(?:[零〇一二两三四五六七八九十]{1,3}分)|(?:\d{1,2}分)|半|一刻|三刻)?))',
  );

  AgendaQuickParseResult? parse(
    String input, {
    required DateTime now,
    AgendaEntryKind defaultKind = AgendaEntryKind.event,
  }) {
    var text = _normalize(input).trim();
    if (text.isEmpty) return null;

    var kind = defaultKind;
    final todo = _todoPrefix.firstMatch(text);
    if (todo != null && todo.start == 0) {
      kind = AgendaEntryKind.todo;
      text = text.substring(todo.end).trim();
    } else {
      final remind = _remindPrefix.firstMatch(text);
      if (remind != null && remind.start == 0) {
        kind = AgendaEntryKind.todo;
        text = text.substring(remind.end).trim();
      } else {
        final event = _eventPrefix.firstMatch(text);
        if (event != null && event.start == 0) {
          kind = AgendaEntryKind.event;
          text = text.substring(event.end).trim();
        }
      }
    }
    if (text.isEmpty) return null;

    // 「今晚」「明早」这种口语先展开，后面的日期与时间段解析共用一套规则。
    text = text
        .replaceAll('今晚', '今天晚上')
        .replaceAll('明晚', '明天晚上')
        .replaceAll('今早', '今天早上')
        .replaceAll('明早', '明天早上')
        .replaceAll('明晨', '明天早上');

    final today = AgendaEntry.dayOnly(now);
    var date = today;
    var explicitDate = false;
    var plainWeekday = false;

    // 1) 完整日期（年月日 / 年-月-日）。
    final fullDate = RegExp(
      r'(\d{4})\s*[年\-/.]\s*(\d{1,2})\s*[月\-/.]\s*(\d{1,2})\s*[日号]?',
    ).firstMatch(text);
    if (fullDate != null) {
      final parsed = _safeDate(
        int.parse(fullDate.group(1)!),
        int.parse(fullDate.group(2)!),
        int.parse(fullDate.group(3)!),
        today.year,
      );
      if (parsed == null) return null;
      date = parsed;
      explicitDate = true;
      text = _removeRange(text, fullDate.start, fullDate.end);
    } else {
      // 2) 月日（跨年时自动取下一次）。
      final monthDay = RegExp(
        r'(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]?',
      ).firstMatch(text);
      if (monthDay != null) {
        var parsed = _safeDate(
          today.year,
          int.parse(monthDay.group(1)!),
          int.parse(monthDay.group(2)!),
          today.year,
        );
        if (parsed == null) return null;
        if (parsed.isBefore(today)) {
          parsed = _safeDate(
            today.year + 1,
            parsed.month,
            parsed.day,
            parsed.year + 1,
          )!;
        }
        date = parsed;
        explicitDate = true;
        text = _removeRange(text, monthDay.start, monthDay.end);
      } else {
        // 3) 斜杠日期（12/20）。
        final slashDate = RegExp(r'(\d{1,2})/(\d{1,2})').firstMatch(text);
        if (slashDate != null) {
          var parsed = _safeDate(
            today.year,
            int.parse(slashDate.group(1)!),
            int.parse(slashDate.group(2)!),
            today.year,
          );
          if (parsed == null) return null;
          if (parsed.isBefore(today)) {
            parsed = _safeDate(
              today.year + 1,
              parsed.month,
              parsed.day,
              parsed.year + 1,
            )!;
          }
          date = parsed;
          explicitDate = true;
          text = _removeRange(text, slashDate.start, slashDate.end);
        }
      }
    }

    // 4) 今天 / 明天 / 后天。
    if (!explicitDate) {
      const relative = <String, int>{
        '大后天': 3,
        '后天': 2,
        '明天': 1,
        '明日': 1,
        '今天': 0,
        '今日': 0,
      };
      for (final entry in relative.entries) {
        final index = text.indexOf(entry.key);
        if (index < 0) continue;
        date = today.add(Duration(days: entry.value));
        explicitDate = true;
        text = _removeRange(text, index, index + entry.key.length);
        break;
      }
    }

    // 5) 周几 / 本周几 / 下周几。
    if (!explicitDate) {
      final weekday = RegExp(
        r'(下周|下星期|下礼拜|本周|这周|本星期|这星期|周|星期|礼拜)\s*'
        r'([一二三四五六日天])',
      ).firstMatch(text);
      if (weekday != null) {
        final prefix = weekday.group(1)!;
        final target = _weekdayOf(weekday.group(2)!);
        final monday = today.subtract(Duration(days: today.weekday - 1));
        if (prefix.startsWith('下')) {
          date = monday.add(Duration(days: 7 + target - 1));
        } else if (prefix.startsWith('本') || prefix.startsWith('这')) {
          date = monday.add(Duration(days: target - 1));
        } else {
          final ahead = (target - today.weekday + 7) % 7;
          date = today.add(Duration(days: ahead));
          plainWeekday = true;
        }
        explicitDate = true;
        text = _removeRange(text, weekday.start, weekday.end);
      }
    }

    // 6) 「全天」优先于具体时刻。
    var allDay = false;
    final allDayMatch = RegExp(r'全天').firstMatch(text);
    if (allDayMatch != null) {
      allDay = true;
      text = _removeRange(text, allDayMatch.start, allDayMatch.end);
    }

    // 7) 时间或时间段。
    int? startMinute;
    int? endMinute;
    var matchedTime = false;
    if (!allDay) {
      final first = _clockPattern.firstMatch(text);
      if (first != null) {
        final period = first.group(1);
        final start = _parseClock(first.group(2)!, period);
        if (start != null) {
          var consumedEnd = first.end;
          int? end;
          final connector = RegExp(
            r'^\s*(?:到|至|~|～|-|—|–)\s*',
          ).firstMatch(text.substring(first.end));
          if (connector != null) {
            final secondStart = first.end + connector.end;
            final second = _clockPattern.matchAsPrefix(text, secondStart);
            if (second != null) {
              end = _parseClock(
                second.group(2)!,
                second.group(1),
                inheritedPeriod: period,
              );
              consumedEnd = second.end;
            }
          }
          text = _removeRange(text, first.start, consumedEnd);
          startMinute = start;
          endMinute = end;
          matchedTime = true;
        }
      }
    }

    // 没有写日期时：时刻已过就顺延到下一次（普通周几顺延一周）。
    if (matchedTime && startMinute != null) {
      // 「晚上12点」解析成 1440，归到次日 00:00。
      if (startMinute >= 24 * 60) {
        startMinute = 0;
        date = date.add(const Duration(days: 1));
        if (endMinute != null && endMinute >= 24 * 60) {
          endMinute = endMinute - 24 * 60;
        }
      }
      // 只写「周五」时算隐式日期：当天这个时刻已过，就顺延到下周同一时刻；
      // 明确写「今天 / 12月18日」则尊重用户原话，不顺延。
      if ((!explicitDate || plainWeekday) &&
          AgendaEntry.isSameDay(date, today)) {
        final nowMinute = now.hour * 60 + now.minute;
        if (startMinute < nowMinute) {
          date = date.add(Duration(days: plainWeekday ? 7 : 1));
        }
      }
    }

    // 8) 地点：优先 @地点；否则识别「在图书馆 302 开会」中的地点。
    var location = '';
    final atLocation = RegExp(r'@([^\s@]+)').firstMatch(text);
    if (atLocation != null) {
      location = atLocation.group(1)!.trim();
      text = _removeRange(text, atLocation.start, atLocation.end);
    } else {
      final inLocation = RegExp(
        r'在([^，,。;；\s]{1,24}?)'
        r'(?=(?:开会|见面|上课|自习|讨论|吃饭|运动|跑步|取|还|办理|参加|'
        r'复习|学习|做|看|听|报|交|领|买|修|休息|约|聚餐|面试|值班|锻炼|睡觉))',
      ).firstMatch(text);
      if (inLocation != null) {
        location = inLocation.group(1)!.trim();
        text = _removeRange(text, inLocation.start, inLocation.end);
      }
    }

    // 9) 清理分隔符，剩下的就是标题。
    var title = text
        .replaceAll(RegExp(r'[，,、;；]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    title = title
        .replaceAll(RegExp(r'^[\s，,。.、;；:：\-–—~～]+'), '')
        .replaceAll(RegExp(r'[\s，,。.、;；:：\-–—~～]+$'), '')
        .trim();
    title = title.replaceFirst(RegExp(r'^的\s*'), '').trim();
    if (title.isEmpty) return null;

    if (kind == AgendaEntryKind.todo) {
      return AgendaQuickParseResult(
        title: title,
        kind: kind,
        date: date,
        startMinute: startMinute,
        endMinute: null,
        allDay: false,
        location: location,
        matchedTime: matchedTime,
        matchedDate: explicitDate,
      );
    }

    if (allDay || !matchedTime) {
      return AgendaQuickParseResult(
        title: title,
        kind: kind,
        date: date,
        startMinute: null,
        endMinute: null,
        allDay: true,
        location: location,
        matchedTime: false,
        matchedDate: explicitDate,
      );
    }

    final start = startMinute!;
    var end = endMinute ?? start + 60;
    if (end <= start) end += 24 * 60;
    if (end - start > 24 * 60) end = start + 24 * 60;
    return AgendaQuickParseResult(
      title: title,
      kind: kind,
      date: date,
      startMinute: start,
      endMinute: end,
      allDay: false,
      location: location,
      matchedTime: true,
      matchedDate: explicitDate,
    );
  }

  static String _normalize(String input) {
    const fullWidth = '０１２３４５６７８９：／－';
    const halfWidth = '0123456789:/-';
    final buffer = StringBuffer();
    for (final unit in input.runes) {
      final char = String.fromCharCode(unit);
      final index = fullWidth.indexOf(char);
      if (index >= 0) {
        buffer.write(halfWidth[index]);
      } else if (char == '　') {
        buffer.write(' ');
      } else {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }

  static String _removeRange(String text, int start, int end) =>
      '${text.substring(0, start)} ${text.substring(end)}';

  static DateTime? _safeDate(int year, int month, int day, int fallbackYear) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final candidate = DateTime(year, month, day);
    if (candidate.month != month || candidate.day != day) return null;
    return candidate;
  }

  static int _weekdayOf(String label) => switch (label) {
    '一' => DateTime.monday,
    '二' => DateTime.tuesday,
    '三' => DateTime.wednesday,
    '四' => DateTime.thursday,
    '五' => DateTime.friday,
    '六' => DateTime.saturday,
    _ => DateTime.sunday,
  };

  static int? _number(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final numeric = int.tryParse(text);
    if (numeric != null) return numeric;
    const digits = <String, int>{
      '零': 0,
      '〇': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    if (!text.contains('十')) {
      int? value;
      for (final char in text.split('')) {
        final digit = digits[char];
        if (digit == null) return null;
        value = (value ?? 0) * 10 + digit;
      }
      return value;
    }
    final parts = text.split('十');
    if (parts.length != 2) return null;
    final tens = parts[0].isEmpty ? 1 : digits[parts[0]];
    final ones = parts[1].isEmpty ? 0 : digits[parts[1]];
    if (tens == null || ones == null) return null;
    return tens * 10 + ones;
  }

  /// 把单个时刻解析为距零点分钟数；`晚上12点` 返回 1440（次日零点）。
  static int? _parseClock(
    String token,
    String? period, {
    String? inheritedPeriod,
  }) {
    final effectivePeriod = period ?? inheritedPeriod;
    int? hour;
    int? minute;
    if (token.contains(':')) {
      final parts = token.split(':');
      if (parts.length != 2) return null;
      hour = int.tryParse(parts[0]);
      minute = int.tryParse(parts[1]);
    } else {
      final point = token.indexOf('点');
      if (point < 0) return null;
      hour = _number(token.substring(0, point));
      final suffix = token.substring(point + 1);
      if (suffix.isEmpty) {
        minute = 0;
      } else if (suffix == '半') {
        minute = 30;
      } else if (suffix == '一刻') {
        minute = 15;
      } else if (suffix == '三刻') {
        minute = 45;
      } else {
        minute = _number(suffix.replaceAll('分', ''));
      }
    }
    if (hour == null || minute == null) return null;
    if (minute < 0 || minute >= 60) return null;
    if (hour < 0 || hour > 24) return null;
    if (hour == 24 && minute != 0) return null;

    if (effectivePeriod == null) {
      if (hour > 23) return null;
      // 中文口语里「3点」通常指下午；早上/凌晨等会显式带时段词。
      if (hour >= 1 && hour <= 6) hour += 12;
    } else if (effectivePeriod == '凌晨' ||
        effectivePeriod == '早上' ||
        effectivePeriod == '早晨' ||
        effectivePeriod == '上午') {
      if (hour == 12) {
        hour = 0;
      }
      if (hour > 23) return null;
    } else if (effectivePeriod == '中午') {
      if (hour >= 1 && hour <= 5) hour += 12;
      if (hour > 23) return null;
    } else {
      // 下午 / 傍晚 / 晚上 / 夜里
      if (hour == 12) {
        if (effectivePeriod == '晚上' || effectivePeriod == '夜里') {
          hour = 24;
        }
      } else if (hour < 12) {
        hour += 12;
      }
      if (hour > 24) return null;
    }
    return hour * 60 + minute;
  }
}
