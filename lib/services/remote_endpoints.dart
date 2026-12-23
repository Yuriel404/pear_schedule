/// 远端内容（更新信息、公告、校历、安装包）的地址。
///
/// 正式构建一律使用默认值（CDN）。本地联调「检测更新」时可用 `--dart-define`
/// 把它们指向本机静态服务器，**无需改动代码**：
///
/// ```powershell
/// flutter run -d emulator-5554 `
///   --dart-define=UPDATE_INFO_URL=http://10.0.2.2:8080/package_info.json `
///   --dart-define=UPDATE_APK_URL=http://10.0.2.2:8080/app-release.apk
/// ```
///
/// 注意：
/// - Android 模拟器访问宿主机要用 `10.0.2.2`（不是 `127.0.0.1`）；
/// - 本应用 AndroidManifest 已设 `usesCleartextTraffic="true"`，明文 http 可用；
/// - 这些是编译期常量，改 `--dart-define` 后要**重新构建/重启**才生效（热重载不算）。
class RemoteEndpoints {
  const RemoteEndpoints._();

  /// 版本指针（更新信息）；App 只认这一份，运行时不会读仓库里的副本。
  static const String packageInfoUrl = String.fromEnvironment(
    'UPDATE_INFO_URL',
    defaultValue:
        'https://course-cdn.njust.store/NJUSTSchedule/package_info.json',
  );

  /// 公告列表。
  static const String noticeUrl = String.fromEnvironment(
    'NOTICE_URL',
    defaultValue: 'https://course-cdn.njust.store/NJUSTSchedule/notice.json',
  );

  /// 云端校历。
  static const String semesterDatesUrl = String.fromEnvironment(
    'SEMESTER_DATES_URL',
    defaultValue:
        'https://course-cdn.njust.store/NJUSTSchedule/semester_dates.json',
  );

  /// 安装包下载地址模板；支持 `{new_version}` 与 `{versionCode}` 占位符。
  static const String apkUrlTemplate = String.fromEnvironment(
    'UPDATE_APK_URL',
    defaultValue:
        'https://course-cdn.njust.store/NJUSTSchedule/releases/download/{new_version}/app-release.apk',
  );

  /// 常用链接表（分组 / 条目 / 地址）。
  ///
  /// 整份表都放在这里，方便运营随时增删链接、替换失效地址而不必发版。
  /// 拉取失败时页面用内置表兜底（详见 CommonLinksRepository）。
  static const String commonLinksUrl = String.fromEnvironment(
    'COMMON_LINKS_URL',
    defaultValue:
        'https://course-cdn.njust.store/NJUSTSchedule/common_links.json',
  );

  /// 感谢名单（按分工分组的贡献者）。
  ///
  /// 整份名单由 headless CMS 维护，App 只读、不写；拉取失败时用内置名单兜底
  /// （详见 AppCreditsCatalog.builtIn）。
  static const String creditsUrl = String.fromEnvironment(
    'CREDITS_URL',
    defaultValue: 'https://course-cdn.njust.store/NJUSTSchedule/credits.json',
  );

  /// 功能开关（灰度 / 审核中功能的远程启停）。
  ///
  /// 拉取失败或字段缺失一律按「关闭」处理——新功能默认不可见，
  /// 只有云端明确打开才放行（详见 RemoteFeatureFlags）。
  static const String featureFlagsUrl = String.fromEnvironment(
    'FEATURE_FLAGS_URL',
    defaultValue:
        'https://course-cdn.njust.store/NJUSTSchedule/feature_flags.json',
  );

  /// 分享服务（本站分享码、房间协作、日历短链与 WakeUp 口令解析）。
  ///
  /// 正式构建默认使用 `https://share.njust.store`；本地联调可用
  /// `--dart-define=SHARE_SERVICE_URL=http://10.0.2.2:8080` 覆盖。
  static const String shareServiceUrl = String.fromEnvironment(
    'SHARE_SERVICE_URL',
    defaultValue: 'https://share.njust.store',
  );

  /// 教务通知镜像服务（`tools/njust-mirrors`）基址。
  ///
  /// 默认指向正式部署 `https://jwc-info.njust.store`；本地联调时用
  /// `--dart-define=JWC_NOTICES_BASE_URL=http://127.0.0.1:8787` 覆盖（不会影响
  /// 正式构建）。Android 模拟器访问宿主机要用 `http://10.0.2.2:8787`，真机要填
  /// 宿主机所在局域网地址；正式 HTTPS 域名则没有这个区别。
  static const String jwcNoticesBaseUrl = String.fromEnvironment(
    'JWC_NOTICES_BASE_URL',
    defaultValue: 'https://jwc-info.njust.store',
  );

  /// 选修课分类表（课程号 / 课程名 → 类别）。
  ///
  /// 2026 版口径（适用 2026 ~ 2029 级）。这份数据由学生维护在
  /// `enhance.njust.store`（非学校系统），Web 端该站已返回
  /// `access-control-allow-origin: *`，可直接跨域请求。
  static const String courseCategoryUrl = String.fromEnvironment(
    'COURSE_CATEGORY_URL',
    defaultValue: 'https://enhance.njust.store/data/xxk.json',
  );

  /// 2022 版选修课分类口径（适用 2022 ~ 2025 级）。
  ///
  /// 与 2026 版使用同一份最新课程清单，只是类别按 2022 版方案归属。
  static const String courseCategory2022Url = String.fromEnvironment(
    'COURSE_CATEGORY_2022_URL',
    defaultValue: 'https://enhance.njust.store/data/xxk_2022.json',
  );

  /// 智慧理工（ehall2）教学周历接口：匿名 POST，按 `XNXQH` 返回各学期
  /// 起始日期（`QSRQ`）、起始周次与结束周次。用于和云端校历、教务处
  /// 教学周历交叉核对开学日期。
  static const String ehall2TeachingWeekUrl = String.fromEnvironment(
    'EHALL2_TEACHING_WEEK_URL',
    defaultValue:
        'https://ehall2.njust.edu.cn/cus/open_api/customizationnew/tgxxsbzksggjxzl/full',
  );
}
