import '../models/course_outline.dart';
import '../models/course_outline_progress.dart';
import 'demo_data.dart';
import 'demo_session.dart';
import 'njust_jwc_service.dart';
import 'official_course_outline_parser.dart';

/// 官方完整课程大纲读取。
///
/// kcdg 的单课 JSON 里保留了源系统地址，其中的 `jx02id` 才是教务大纲页真正
/// 需要的内部 ID。这里只把镜像当作 ID 索引，正文通过当前登录态进入 WebVPN
/// 课程总库读取完整版；任一环节失败都返回 null，由调用方继续展示 kcdg。
class OfficialCourseOutlineService {
  const OfficialCourseOutlineService(this._api, [this._demoSession]);

  final NjustJwcService _api;
  final DemoSession? _demoSession;

  /// 最近一次失败的原因（服务层记录，界面用来解释为什么还是镜像内容）。
  String? get lastFailureReason => _api.outlineFailureReason;

  /// [onStep] 会把「正在换票 / 正在开培养方案页 / 正在读正文」推给界面，
  /// 官方链路本身要四五跳，没有这层反馈就只能干转圈。
  Future<CourseOutlineData?> fetch(
    CourseOutlineData mirror, {
    void Function(CourseOutlineStep step)? onStep,
  }) async {
    if (_demoSession?.active ?? false) {
      return DemoData.courseOutline(mirror.code, isOfficial: true);
    }
    if (mirror.isOfficial) return mirror;
    var outlineId = officialOutlineIdFromSource(mirror.source);
    if (outlineId == null) {
      // 镜像没收录这门课（或收录了但没带 source）时，用课程号去培养方案页
      // 反查 jx02id——官方会陆续新录入大纲，镜像同步总是慢一截。
      //
      // 这一步要翻培养方案，可能几十页 POST，是最费时的一跳，必须报进度：
      // 不报的话用户看到的就是「点了大纲，一直转圈」。
      onStep?.call(CourseOutlineStep.resolve);
      outlineId = await _api.courseOutlineIdFor(mirror.code);
    }
    if (outlineId == null) return null;
    try {
      final html = await _api.fetchOfficialCourseOutlineHtml(
        outlineId,
        onStep: onStep,
      );
      if (html == null) return null;
      return parseOfficialCourseOutlineHtml(
        html,
        expectedCode: mirror.code,
        sourceUrl: NjustJwcService.officialCourseOutlineUrl(outlineId),
      );
    } catch (_) {
      return null;
    }
  }
}

/// 从 kcdg 的源地址里提取官方 `jx02id`。
String? officialOutlineIdFromSource(String source) {
  final raw = source.trim();
  if (raw.isEmpty) return null;
  final uri = Uri.tryParse(raw);
  final fromUri = uri?.queryParameters['jx02id']?.trim();
  if (fromUri != null && fromUri.isNotEmpty) return fromUri;
  final match = RegExp(r'(?:[?&])jx02id=([^&]+)').firstMatch(raw);
  final value = match?.group(1)?.trim();
  if (value == null || value.isEmpty) return null;
  return Uri.decodeQueryComponent(value);
}
