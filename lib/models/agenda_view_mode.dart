/// 日程页的呈现方式。
///
/// 日、月按时间范围展示，最后一种是全局分组清单；周视图由原课表页承载。
/// 枚举名会写入偏好存档，新增值只能追加，已有值不要改名。
enum AgendaViewMode {
  /// 单日时间轴。
  timeline,

  /// 月历 + 选中日清单。
  month,

  /// 今天 / 本周 / 更晚 / 未安排 / 已完成 分组清单。
  grouped,
}

/// 月视图的信息密度。
///
/// 紧凑单元格只显示一条事项色条，舒适单元格显示两条；两者都保留
/// 选中日清单，所以调小密度不会丢失可读入口。
enum AgendaCalendarDensity { compact, comfortable }

extension AgendaViewModeLabel on AgendaViewMode {
  String get shortLabel => switch (this) {
    AgendaViewMode.timeline => '日',
    AgendaViewMode.month => '月',
    AgendaViewMode.grouped => '清单',
  };

  String get fullLabel => switch (this) {
    AgendaViewMode.timeline => '日视图',
    AgendaViewMode.month => '月视图',
    AgendaViewMode.grouped => '清单视图',
  };
}

extension AgendaCalendarDensityLabel on AgendaCalendarDensity {
  String get label => switch (this) {
    AgendaCalendarDensity.compact => '紧凑',
    AgendaCalendarDensity.comfortable => '舒适',
  };
}
