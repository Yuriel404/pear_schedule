import 'semester_date_catalog.dart';

/// 某个学期的「参考日期」与本地设置之间的关系。
///
/// 数据模型里有四个角色：
/// - **教务处系统**：学校官方系统返回的学期日期（外部来源一）；
/// - **云端校历**：本应用维护的校历数据（外部来源二）；
/// - **智慧理工教学周历**：ehall2 教学周历接口返回的已发布日期（外部来源三）；
/// - **本地设置**：用户主动设置/确认的日期，永远是用户的最终选择。
///
/// 三个外部来源是互补关系而不是覆盖关系，因此需要弹窗的情况：
/// - 来源之间一致（或只有一个来源）、与本地不同 → 询问是否采用参考日期；
/// - 来源之间互相冲突 → 展示差异，让用户自己挑（不强推任何一个）；
/// - 本地未设置且智慧理工教学周历有值、各来源无冲突 → 直接采用，不询问。
enum SemesterSyncKind {
  /// 用户关闭了同步：什么都不做，也不提示。
  disabled,

  /// 参考数据还没拿到（首次打开尚在网络请求中、或拉取失败）。
  /// 不报「获取失败」，只说暂时没拿到。
  unavailable,

  /// 三个来源都没有这个学期：友好提示，**不算错误**。
  missing,

  /// 来源之间一致（或只有一个来源），但与本地设置不同（或本地未设置）。
  referenceMismatch,

  /// 本地未设置，但各参考来源一致且智慧理工教学周历提供了日期：
  /// 无需询问用户，直接采用该接口值。
  autoAdopt,

  /// 教务处、云端校历或智慧理工教学周历给出的日期互相冲突：展示差异，由用户选择。
  sourceConflict,
}

/// 一次同步的判断结果：要不要打扰用户、展示哪些日期、按钮叫什么。
///
/// 日期本身不拼进 [message]：弹窗会按来源分行展示（教务处系统 / 云端校历 /
/// 当前设置），来源信息只在存在差异时才值得展示。
class SemesterSyncPlan {
  const SemesterSyncPlan._({
    required this.semester,
    required this.kind,
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.cancelLabel,
    this.jwcDate,
    this.cloudDate,
    this.ehall2Date,
    this.localDate,
  });

  /// 参考数据与本地不一致（三个来源一致，或只有一个/部分来源）。
  factory SemesterSyncPlan.referenceMismatch({
    required String semester,
    DateTime? jwcDate,
    DateTime? cloudDate,
    DateTime? ehall2Date,
    DateTime? localDate,
  }) {
    assert(
      jwcDate != null || cloudDate != null || ehall2Date != null,
      '至少要有一个参考来源',
    );
    final hasLocal = localDate != null;
    return SemesterSyncPlan._(
      semester: semester,
      kind: SemesterSyncKind.referenceMismatch,
      jwcDate: jwcDate,
      cloudDate: cloudDate,
      ehall2Date: ehall2Date,
      localDate: localDate,
      title: hasLocal ? '开学日期不一致' : '获取到参考日期',
      message: hasLocal
          ? '检测到 $semester 学期设置的开学日期与参考日期不同。\n\n是否使用参考日期？'
          : '检测到 $semester 学期的参考日期。\n\n是否使用它作为学期开始日期？',
      confirmLabel: '使用参考日期',
      cancelLabel: hasLocal ? '保留本地设置' : '稍后自己设置',
    );
  }

  /// 本地未设置，且教务处、云端校历、智慧理工教学周历之间没有冲突：
  /// 直接采用智慧理工教学周历给出的日期，不弹窗询问。
  factory SemesterSyncPlan.autoAdopt({
    required String semester,
    required DateTime ehall2Date,
    DateTime? jwcDate,
    DateTime? cloudDate,
  }) {
    return SemesterSyncPlan._(
      semester: semester,
      kind: SemesterSyncKind.autoAdopt,
      jwcDate: jwcDate,
      cloudDate: cloudDate,
      ehall2Date: ehall2Date,
      title: '已获取到开学日期',
      message:
          '各参考来源一致，已自动采用智慧理工教学周历日期 '
          '${formatSemesterDate(ehall2Date)}。',
      confirmLabel: '使用参考日期',
      cancelLabel: '稍后自己设置',
    );
  }

  /// 三个参考来源互相冲突：展示差异，由用户选择，不强推任何一个。
  factory SemesterSyncPlan.sourceConflict({
    required String semester,
    DateTime? jwcDate,
    DateTime? cloudDate,
    DateTime? ehall2Date,
    DateTime? localDate,
  }) {
    final hasLocal = localDate != null;
    return SemesterSyncPlan._(
      semester: semester,
      kind: SemesterSyncKind.sourceConflict,
      jwcDate: jwcDate,
      cloudDate: cloudDate,
      ehall2Date: ehall2Date,
      localDate: localDate,
      title: '开学日期存在不同来源',
      message:
          '检测到 $semester 学期不同来源提供的日期不一致，'
          '请选择要使用的日期。',
      confirmLabel: hasLocal ? '保留本地设置' : '',
      cancelLabel: hasLocal ? '' : '稍后自己设置',
    );
  }

  /// 三个来源都没有这个学期：友好提示，**不报错**。
  factory SemesterSyncPlan.missing(String semester) {
    return SemesterSyncPlan._(
      semester: semester,
      kind: SemesterSyncKind.missing,
      title: '',
      message:
          '教务处系统、云端校历与智慧理工教学周历均未提供 $semester 的开学日期，'
          '可在「设置 → 学期开始日期」手动选择。',
      confirmLabel: '',
      cancelLabel: '',
    );
  }

  /// 参考数据暂时没拿到（尚未拉取 / 拉取失败）。
  factory SemesterSyncPlan.unavailable(String semester) {
    return SemesterSyncPlan._(
      semester: semester,
      kind: SemesterSyncKind.unavailable,
      title: '',
      message:
          '暂时没有获取到 $semester 的开学日期，'
          '可稍后重试或在「设置 → 学期开始日期」手动选择。',
      confirmLabel: '',
      cancelLabel: '',
    );
  }

  /// 学期标识（教务系统的原始取值，例如 `2026-2027-1`）。
  final String semester;

  final SemesterSyncKind kind;

  /// 教务处系统提供的开学日期；没有该来源时为 null。
  final DateTime? jwcDate;

  /// 云端校历提供的开学日期；没有该来源时为 null。
  final DateTime? cloudDate;

  /// 智慧理工（ehall2）教学周历提供的开学日期；没有该来源时为 null。
  final DateTime? ehall2Date;

  /// 本地当前的开学日期；未设置时为 null。
  final DateTime? localDate;

  /// 弹窗标题；只需要轻提示时为空串。
  final String title;

  /// 弹窗里的问句（来源明细由弹窗按字段分行展示，不拼在这里）。
  final String message;

  /// 主按钮文案；冲突弹窗的主按钮是「保留本地设置」。
  final String confirmLabel;

  /// 次按钮文案。
  final String cancelLabel;

  /// 教务处、云端校历或智慧理工教学周历是否同时有值且互相冲突。
  bool get hasConflict => kind == SemesterSyncKind.sourceConflict;

  /// 参考日期：各来源一致（或只有一个来源）时的可用值；冲突时为 null。
  DateTime? get referenceDate =>
      hasConflict ? null : (jwcDate ?? cloudDate ?? ehall2Date);

  /// 是否需要弹窗询问用户。
  bool get needsPrompt =>
      kind == SemesterSyncKind.referenceMismatch ||
      kind == SemesterSyncKind.sourceConflict;

  /// 是否应当无询问直接采用智慧理工教学周历日期。
  bool get willAutoAdopt => kind == SemesterSyncKind.autoAdopt;

  /// 是否需要给一句不打断操作的提示。
  bool get needsNotice =>
      kind == SemesterSyncKind.missing || kind == SemesterSyncKind.unavailable;

  /// 参考数据与本地是否完全一致（不需要任何提示）。
  bool get isConsistent {
    final reference = referenceDate;
    if (reference == null) return false;
    final local = localDate;
    return local != null &&
        reference.year == local.year &&
        reference.month == local.month &&
        reference.day == local.day;
  }

  @override
  String toString() => 'SemesterSyncPlan(${kind.name}, $semester)';
}
