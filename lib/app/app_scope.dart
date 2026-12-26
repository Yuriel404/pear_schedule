import 'dart:async';

import '../repositories/notice_repository.dart';
import '../repositories/common_links_repository.dart';
import '../repositories/jwc_notices_repository.dart';
import '../repositories/employment_repository.dart';
import '../repositories/mentor_directory_repository.dart';
import '../repositories/mentor_roster_repository.dart';
import '../repositories/credits_repository.dart';
import '../repositories/feature_flag_repository.dart';
import '../repositories/update_repository.dart';
import '../repositories/links_repository.dart';
import '../services/app_metadata_service.dart';
import '../services/build_info_service.dart';
import '../services/app_update_service.dart';
import '../services/remote_content_service.dart';
import '../services/jwc_notices_service.dart';
import '../services/employment_service.dart';
import '../services/njust_session.dart';
import '../services/server_clock.dart';
import '../services/diagnostic/alert_center.dart';
import '../services/diagnostic_log.dart';
import '../services/diagnostic_store.dart';
import '../services/demo_session.dart';
import '../services/dev_mode_service.dart';
import '../services/external_link_service.dart';
import '../services/storage_cleanup.dart';
import '../services/session_persistence.dart';
import '../background/background_sync_controller.dart';
import '../background/background_sync_run_log.dart';
import '../background/background_sync_scheduler.dart';
import '../background/background_sync_service.dart';
import '../background/background_sync_state.dart';
import '../background/dorm_energy_background_refresher.dart';
import '../services/exam_score_alerts.dart';
import '../services/notification_service.dart';
import '../services/today_widget_sync.dart';
import '../services/course_notification_sync.dart';
import '../services/course_week_change_reminder.dart';
import '../viewmodels/about_view_model.dart';
import '../viewmodels/links_view_model.dart';
import '../viewmodels/notice_view_model.dart';
import 'package:flutter/widgets.dart';
import '../models/credential_models.dart';
import '../models/pomodoro.dart';
import '../repositories/pomodoro_repository.dart';
import '../viewmodels/credential_manager_view_model.dart';
import '../viewmodels/pomodoro_view_model.dart';
import '../services/credential_lifecycle.dart';
import '../services/ecard_energy_service.dart';
import '../services/evaluation_service.dart';
import '../services/njust_jwc_service.dart';
import '../services/preferences_service.dart';
import '../services/account_center_controller.dart';
import '../services/account_center_feature.dart';
import '../services/oauth_callback_capture.dart';
import '../services/image_picker_service.dart';
import '../repositories/account_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/scores_repository.dart';
import '../repositories/evaluation_completion_store.dart';
import '../repositories/feature_guide_store.dart';
import '../repositories/score_simulation_repository.dart';
import '../repositories/exams_repository.dart';
import '../repositories/settings_repository.dart';
import '../repositories/semester_sync_repository.dart';
import '../repositories/classroom_repository.dart';
import '../repositories/classroom_schedule_repository.dart';
import '../repositories/course_teacher_repository.dart';
import '../repositories/teacher_schedule_repository.dart';
import '../repositories/agenda_repository.dart';
import '../repositories/agenda_repository_factory.dart';
import '../data/agenda_database.dart';
import '../models/agenda_entry.dart';
import '../data/agenda_guest_merge.dart';
import '../services/agenda_reminder_gateway.dart';
import '../services/agenda_reminder_scheduler.dart';
import '../data/agenda_legacy_migrator.dart';
import '../services/teacher_directory_store.dart';
import '../viewmodels/session_actions.dart';
import '../viewmodels/root_view_model.dart';
import '../viewmodels/login_view_model.dart';
import '../viewmodels/schedule_view_model.dart';
import '../viewmodels/course_location_view_model.dart';
import '../viewmodels/lost_found_view_model.dart';
import '../viewmodels/zxzx_consult_view_model.dart';
import '../viewmodels/agenda_view_model.dart';
import '../viewmodels/scores_view_model.dart';
import '../viewmodels/evaluation_view_model.dart';
import '../viewmodels/exams_view_model.dart';
import '../viewmodels/custom_courses_view_model.dart';
import '../viewmodels/settings_view_model.dart';
import '../viewmodels/semester_sync_view_model.dart';
import '../viewmodels/background_settings_view_model.dart';
import '../viewmodels/apps_view_model.dart';
import '../viewmodels/classroom_schedule_view_model.dart';
import '../viewmodels/free_classrooms_view_model.dart';
import '../viewmodels/network_channel_view_model.dart';
import '../viewmodels/network_diagnostic_view_model.dart';
import '../viewmodels/teacher_schedule_view_model.dart';
import '../viewmodels/course_selection_view_model.dart';
import '../services/course_category_service.dart';
import '../services/course_outline_service.dart';
import '../services/mentor_mirror_service.dart';
import '../services/official_course_outline_service.dart';
import '../services/webvpn_channel.dart';

/// Composition root. No process-global mutable application state.
class AppDependencies {
  AppDependencies({
    PreferencesService? storage,
    NjustJwcService? api,
    ImagePickerService? images,
    // 测试用：注入内存评教接口，避免页面测试访问真实教务。
    EvaluationGateway? evaluationGateway,
    // 测试用：跳过提交后等待教务回显的延时。
    Future<void> Function(Duration)? evaluationDelay,
    // 测试用：可在评教全部完成后替换默认的成绩刷新。
    Future<void> Function()? evaluationCompletedAction,
    // 测试用：传一个内存库，避免测试进程去碰真实数据库文件。
    AgendaDatabase? agendaDatabase,
  }) {
    final preferences = storage ?? SharedPreferencesService();
    _preferences = preferences;
    demoSession = DemoSession();
    // 后台同步写回磁盘后，前台内存里的副本会过期（App 一直在后台时尤其明显），
    // 回到前台按这里的时间戳补一次本地读取。
    _backgroundSyncState = BackgroundSyncStateStore(preferences);
    // 后台每次运行的记录（"到底跑没跑、为什么停"就靠它回答），设置页可查看。
    backgroundSyncRunLog = BackgroundSyncRunLog(preferences);
    // 告警中心与日志实例在这里装配：日志负责落盘，告警负责"要不要打扰用户"。
    alertCenter = DiagnosticAlertCenter();
    diagnostics = DiagnosticLog(
      preferences,
      createDiagnosticStore(preferences),
      alerts: alertCenter,
    );
    // 课程编号详情：单课大纲按明确提供的课程编号缓存，不按课程名猜测编号。
    courseOutlines = CourseOutlineService(
      diagnostics: diagnostics,
      demoSession: demoSession,
    );
    // 设备时钟校准：公告的投放时间窗由客户端判断，判断用的"现在"以 CDN 响应头
    // 的 `Date` 为准（详见 ServerClock）。它只是旁路——校准不上就退回设备时间。
    serverClock = ServerClock(diagnostics: diagnostics);
    // 会话 Cookie 落盘：教务与研讨室（换 WebVPN 门票）共用同一份，
    // 研讨室那边靠它拿到 CASTGC 静默换票，不用再输一次密码。
    sessionPersistence = PreferencesSessionPersistence(preferences);
    // 凭据生命周期日志：只记状态、时间与值指纹，不落 Cookie / ST 原文。
    final credentialJournal = CredentialJournal(preferences);
    _api =
        api ??
        NjustJwcService(
          diagnostics: diagnostics,
          sessionPersistence: sessionPersistence,
          demoSession: demoSession,
          credentialSink: credentialJournal,
          // 官方大纲的 WebVPN 路径缓存要落盘，冷启动才不用重走换票。
          preferences: preferences,
        );
    // 测试注入的 api 也接到同一份凭据日志上。
    _api.credentialSink = credentialJournal;
    officialCourseOutlines = OfficialCourseOutlineService(_api, demoSession);
    account = LocalAccountRepository(
      _api,
      preferences,
      demoSession: demoSession,
      ecardService: EcardEnergyService(
        sessionPersistence: sessionPersistence,
        diagnostics: diagnostics,
      ),
    );
    credentialManager = CredentialManagerViewModel(
      journal: credentialJournal,
      readSnapshot: _api.readCredentialCookieSnapshot,
      probeServiceTicket: _api.probeServiceTicket,
      refreshSession: _refreshCasCredentials,
    );
    unawaited(credentialManager.restore());
    // 账号中心与教务账号是两套凭据：教务走学校代理，账号中心直连
    // verify.njust.store 与 auth2.njust.store。这里装配状态中枢，并把当前
    // 学校会话的换票能力交给它：登录成功后自动建号，设置页也可手动重试绑定。
    accountCenter = AccountCenterController(
      preferences: preferences,
      issueServiceTicket: account.issueServiceTicket,
    );
    if (kAccountCenterEnabled) {
      // 启动即恢复本地账号中心状态：已设过独立密码或已绑定微信 / QQ 的用户，
      // 不必再走一次破冰；不等待，读不到就等价于首次使用。
      unawaited(accountCenter.restore());
      // 授权回调：整页跳转回来时地址栏上带着 code 与 state。取走参数时已经把
      // 它们从地址栏抹掉，这里只负责换票；失败记错误，不打断启动。
      final oauthCallback = takeOAuthCallbackParams();
      if (oauthCallback != null) {
        unawaited(_completeOAuthCallback(accountCenter, oauthCallback));
      }
    }
    // 会话中途失效时，只要用户没有手动退出（本地仍保存着账号密码），就由服务层
    // 用这份凭据静默重登并重放请求，避免打扰用户；退出登录后凭据被清除，
    // 这里自然取不到值，退回到“提示重新登录”。
    _api.silentReloginCredentialsProvider = () {
      if (!account.hasSavedCredentials) return null;
      return SilentReloginCredentials(
        username: account.savedUsername!,
        password: account.savedPassword!,
        isGraduateAccount: account.savedIsGraduateAccount,
      );
    };
    _api.onSilentReloginSucceeded = account.markSessionRestored;
    scheduleRepository = LocalScheduleRepository(
      _api,
      preferences,
      demoSession: demoSession,
      // 备注存档与自定义课程按学号分档；学号由账号仓库持有，
      // 且只在登录成功后更新，界面无法指定。
      accountKeyProvider: () => account.lastLoginStudentId,
    );
    scoresRepository = LocalScoresRepository(
      _api,
      preferences,
      demoSession: demoSession,
    );
    // 已评教课程按学号分档：评教完成后成绩列仍可能返回“请评教”，成绩页
    // 靠这份记录显示“已评教，成绩待公布”，换号后互不影响。
    evaluationCompletions = EvaluationCompletionStore(preferences);
    unawaited(evaluationCompletions.restore());
    featureGuides = FeatureGuideStore(preferences);
    // 模拟成绩是独立存档：只在用户点「保存」时落盘，与真实成绩完全分开。
    scoreSimulationRepository = LocalScoreSimulationRepository(
      preferences,
      demoSession: demoSession,
      // 模拟成绩按学号分档：共享设备换号后不显示上一个账号的模拟改动。
      accountKeyProvider: () => account.lastLoginStudentId,
    );
    examsRepository = LocalExamsRepository(
      _api,
      preferences,
      demoSession: demoSession,
      // 自建考试按学号隔离：共享设备换号登录后不该看到别人的补考安排。
      accountKeyProvider: () => account.lastLoginStudentId,
    );
    settingsRepository = LocalSettingsRepository(
      preferences,
      images ?? ImagePickerService(),
      demoSession: demoSession,
    );
    // 网络通道是进程级状态（网络层不持有设置对象）。启动时装一次，
    // 之后设置改动由监听同步，切换账号不需要重新装配。
    //
    // 监听注册要等到 networkChannel（自检状态）建好之后：设置对象在装配期间
    // 就会通知，提前注册会碰到还没初始化的字段。
    WebVpnChannel.configure(settingsRepository.networkChannel);
    _syncedChannel = settingsRepository.networkChannel;
    classrooms = ClassroomRepository(_api);
    // 教室课表：整楼整周数据在仓库里做内存在场缓存；上次浏览的校区/教学楼
    // 也由它自己保管（只服务这个页面，不塞进全局设置接口）。
    classroomScheduleRepository = ClassroomScheduleRepository(
      _api,
      preferences,
    );
    // 教师名单缓存：约 4190 条 JSON，落在应用支持目录（Web 端退化为 localStorage），
    // 与学期无关，全局一份；名单抓不到时不影响其余功能。
    teacherScheduleRepository = LocalTeacherScheduleRepository(
      _api,
      createTeacherDirectoryStore(preferences),
      demoSession: demoSession,
    );
    // 考试 / 成绩「新增提醒」的判定与去重。成绩快照按学号分档：当前学号
    // 由账号仓库注入，换号后各比各的，不会把 A 的成绩当成 B 的“已移除”。
    // 要在 session 之前建好：SessionActions.restoreCaches 结束时会用它把
    // 本地缓存登记为提醒基线。
    alerts = ExamScoreAlertService(
      preferences,
      studentIdProvider: () => account.lastLoginStudentId,
    );
    // 系统通知（考试安排、成绩出分）；平台不支持时自动静默。
    notifications = AppNotificationService(diagnostics: diagnostics);
    // 后台周期检查（考试 / 成绩）的注册状态机：它只负责"注册还是取消"，
    // 真正的同步逻辑在 lib/background/background_sync_service.dart。
    backgroundSyncController = BackgroundSyncController(
      settingsRepository,
      account,
      alerts,
      storage: preferences,
      runLog: backgroundSyncRunLog,
    );
    // 课程号 → 任课教师（成绩表没有教师列，课表里有）：课表同步时顺手记录，
    // 成绩里出现、本地却没有的学期由 SessionActions 在启动后补齐。
    // 要在 session 之前建好。
    courseTeachers = LocalCourseTeacherRepository(_api, preferences);
    // 桌面小组件的数据源：监听课表、开学日期与考试，变化后防抖写入。
    todayWidget = TodayWidgetSync(
      schedule: scheduleRepository,
      settings: settingsRepository,
      exams: examsRepository,
      courseTeachers: courseTeachers,
      storage: preferences,
    );
    courseNotification = CourseNotificationSync(
      schedule: scheduleRepository,
      settings: settingsRepository,
    );
    // 周次变化提醒：自己监听课表与设置，变化后防抖重算；这里只负责构造。
    weekChangeReminder = CourseWeekChangeReminder(
      schedule: scheduleRepository,
      settings: settingsRepository,
      notifications: notifications,
      storage: preferences,
    );
    session = SessionActions(
      account,
      scheduleRepository,
      scoresRepository,
      examsRepository,
      settingsRepository,
      courseTeachers: courseTeachers,
      scoreSimulations: scoreSimulationRepository,
      alerts: alerts,
      diagnostics: diagnostics,
      accountCenter: accountCenter,
    );
    final metadata = AppMetadataService();
    final updateInstaller = AppUpdateService(diagnostics: diagnostics);
    final updates = UpdateRepository(metadata, updateInstaller);
    // 更新信息与公告是两个独立接口：各自请求、各自解析、各自失败。
    // 任一环节出问题都只返回空结果，界面据此静默跳过，不做任何提示。
    final noticeRepository = NoticeRepository(
      RemoteContentService(diagnostics: diagnostics, clock: serverClock),
      metadata,
      preferences,
      clock: serverClock,
    );
    // 「关于」里的检查更新也读同一份远端指针，因此与公告 / 胶囊共用这个仓储：
    // 判断"有没有更新"的口径处处一致，不会一处说有、另一处说没有。
    about = AboutViewModel(updates, noticeRepository);
    notices = NoticeViewModel(noticeRepository, updates);
    // 开发模式：备份页长按「备份包含」标题开启，仅本次运行有效。
    // 必须先于 featureFlags 赋值，后者读它决定是否绕过云端开关。
    devMode = DevModeService();
    // 云端功能开关（如百度网盘审核期置灰）：与公告同源的 CDN，各自独立请求。
    featureFlags = FeatureFlagRepository(
      RemoteContentService(diagnostics: diagnostics, clock: serverClock),
      devMode: devMode,
    );
    links = LinksViewModel(LinksRepository(ExternalLinkService()));
    // 常用链接表：与公告 / 开关同源的 CDN，拉取失败由仓储回落到内置表。
    commonLinks = CommonLinksRepository(
      RemoteContentService(diagnostics: diagnostics, clock: serverClock),
    );
    // 感谢名单：「感谢名单」页里的几组人，由 headless CMS 维护，拉不到用内置名单。
    credits = CreditsRepository(
      RemoteContentService(diagnostics: diagnostics, clock: serverClock),
    );
    // 导师信息：数据来自导师信息镜像，纯静态 JSON，无鉴权，不经过学校会话，
    // 所以单独一条通路。两个仓储共用一个客户端，连接可以复用。
    final mentorMirror = MentorMirrorService();
    mentorDirectory = MentorDirectoryRepository(preferences, mentorMirror);
    // 学院名单与导师档案按需取、各自落盘：名单按学院缓存七天，档案按导师缓存，
    // 超出上限从最旧的开始回收；照片只在进程内按档案键缓存，不进存档。
    mentorRoster = MentorRosterRepository(preferences, mentorMirror);
    buildInfo = BuildInfoService();
    // 存储清理：清掉之后都能自动恢复的项目（图片缓存、日志、安装包、教务缓存、
    // 临时文件）。清空教务缓存要走仓库自己的 clearRemoteState，界面才能同步变空。
    storageCleanup = createStorageCleanupService(
      preferences: preferences,
      diagnostics: diagnostics,
      updates: updateInstaller,
      clearRemoteDataCache: () async {
        await scheduleRepository.clearRemoteState();
        await scoresRepository.clearRemoteState();
        await examsRepository.clearRemoteState();
      },
      // 后加的两种缓存（教师名单、课程教师对照）由各自的仓库自己报账：
      // 统计与清空都写在仓库里，以后再加缓存不必改清理服务的签名。
      extraItems: [
        // 只登记演示分区。正式学号与游客分区的日程是不可再生的用户数据：
        // 清理页的定位是「清掉之后能自动恢复的缓存」，把用户内容放进来，一次
        // 误点就会永久丢失。P2 云同步上线前不改变这条边界。
        StorageCleanupExtraItem(
          target: StorageCleanupTarget.demoAgendaData,
          title: '演示模式的日程',
          description: '本地演示里新增的日程与待办',
          note: '清除后重新进入演示会重新生成示例内容',
          measure: () => agendaRepository.partitionBytes(AgendaAccounts.demo),
          clear: () async {
            await agendaRepository.wipePartition(AgendaAccounts.demo);
          },
        ),
        StorageCleanupExtraItem(
          target: StorageCleanupTarget.teacherDirectoryCache,
          title: '教师名单缓存',
          description: '蹭课查询用的全校教师名单与院系对照',
          note: '清除后下次查询会重新同步一次',
          measure: teacherScheduleRepository.cacheBytes,
          clear: teacherScheduleRepository.clearCache,
        ),
        StorageCleanupExtraItem(
          target: StorageCleanupTarget.courseTeacherCache,
          title: '课程教师对照',
          description: '成绩页显示教师用的「课程号 → 教师」表',
          note: '清除后进入成绩页会重新抓一次',
          measure: courseTeachers.cacheBytes,
          clear: courseTeachers.clearCache,
        ),
      ],
    );
    // 云端校历：一个 JSON 里放着全部学期的开学日期。
    // 它（像公告一样）随时可能拉不到，失败只记日志，不产生任何用户可见的反馈。
    // 云端缺某个学期时，用已登录的教务处会话查「教学周历」作为回退来源。
    semesterSyncRepository = LocalSemesterSyncRepository(
      // 校历请求同样落在同一台 CDN 上，顺带多一个校准样本。
      RemoteContentService(diagnostics: diagnostics, clock: serverClock),
      settingsRepository,
      preferences,
      demoSession: demoSession,
      fetchFromAcademicAffairs: (term) =>
          _api.fetchSemesterStartDateFromJxzl(semesterName: term),
    );
    semesterSync = SemesterSyncViewModel(
      semesterSyncRepository,
      diagnostics: diagnostics,
    );
    root = AppViewModel(
      account,
      scheduleRepository,
      settingsRepository,
      semesterSyncRepository,
      session,
      diagnostics: diagnostics,
    );
    login = LoginViewModel(
      account,
      scheduleRepository,
      scoresRepository,
      settingsRepository,
      session,
    );
    schedule = ScheduleViewModel(
      account,
      scheduleRepository,
      examsRepository,
      settingsRepository,
    );
    scores = ScoresViewModel(
      account,
      scoresRepository,
      session,
      courseTeachers,
      settingsRepository,
      scheduleRepository,
      scoreSimulationRepository,
      evaluationCompletions,
    );
    evaluation = EvaluationViewModel(
      evaluationGateway ?? _api,
      storage: preferences,
      accountKeyProvider: () => account.lastLoginStudentId,
      isLoggedInProvider: () => account.isLoggedIn,
      delay: evaluationDelay,
      completionStore: evaluationCompletions,
      onEvaluationCompleted:
          evaluationCompletedAction ?? scores.refreshAfterEvaluation,
    );
    // 选课情况汇总：成绩复用 scoresRepository 的缓存与请求通路，这里只多一个
    // 「课程号/课程名 → 选修类别」的远端分类表。
    courseCategories = CourseCategoryService(
      diagnostics: diagnostics,
      demoSession: demoSession,
    );
    courseSelection = CourseSelectionViewModel(
      account,
      scoresRepository,
      session,
      courseCategories,
      preferences,
    );
    exams = ExamsViewModel(
      account,
      scheduleRepository,
      examsRepository,
      session,
      courseTeachers,
    );
    customCourses = CustomCoursesViewModel(scheduleRepository);
    settings = SettingsViewModel(settingsRepository);
    backgroundSettings = BackgroundSettingsViewModel(settingsRepository);
    apps = AppsViewModel(
      account,
      scheduleRepository,
      scoresRepository,
      examsRepository,
      settingsRepository,
    );
    // 教务通知镜像：公开只读接口 + 本地未读新通知状态，供页面与应用中心角标共用。
    jwcNotices = JwcNoticesRepository(
      preferences: preferences,
      service: JwcNoticesService(diagnostics: diagnostics),
    );
    // 就业信息：公开接口 + 第一页本地短时缓存，跨页面复用同一份内存缓存与预取。
    employment = EmploymentRepository(
      preferences: preferences,
      service: EmploymentService(
        sessionFactory: () => NjustSession(diagnostics: diagnostics),
      ),
    );
    freeClassrooms = FreeClassroomsViewModel(
      account,
      scheduleRepository,
      settingsRepository,
      classrooms,
    );
    classroomSchedule = ClassroomScheduleViewModel(
      account,
      scheduleRepository,
      settingsRepository,
      classroomScheduleRepository,
    );
    teacherSchedule = TeacherScheduleViewModel(
      account,
      scheduleRepository,
      settingsRepository,
      teacherScheduleRepository,
    );
    // 与「教师课表查询」并列的另一个入口：按课程名 / 院系查上课地点。
    // 两者共用教师名单缓存与两条查询通路（同一个 repository），但页面状态
    // 各自独立——入口、页面、ViewModel 都是分开的。
    courseLocation = CourseLocationViewModel(
      account,
      scheduleRepository,
      settingsRepository,
      teacherScheduleRepository,
    );
    // 网络诊断是独立的主动检测工具；服务可达性与端口检测不依赖账号，
    // 凭据链路测试则通过凭据管理器读取当前会话并签发/校验 ST。
    networkDiagnostic = NetworkDiagnosticViewModel(
      credentialProbe: credentialManager.runDiagnosticChecks,
    );
    // 通道自检要发真实的校内请求（含换票），因此必须拿着教务会话。
    networkChannel = NetworkChannelViewModel(_api);
    settingsRepository.addListener(_syncWebVpnChannel);
    // 失物招领：ehall 旧门户的微应用，只读；Web 端受跨域限制不提供入口。
    lostFound = LostFoundViewModel(_api);
    // 师生服务平台（在线咨询）：同一个 ehall 旧门户的微应用，带提问 / 追问 /
    // 删除等学生本人可用的写操作；Web 端同样受跨域限制不提供入口。
    zxzxConsult = ZxzxConsultViewModel(_api);
    // 日程与待办：按数据分区隔离（正式学号 / guest / demo）。移动端与桌面端走
    // Drift，Web 端走 SharedPreferences，两者行为由共享契约测试约束。
    // 构造时按「此刻的账号状态」定分区；账号恢复与登录退出后由
    // [_syncAgendaAccount] 切到新分区，切号不会串数据。
    agendaRepository = createAgendaRepository(
      preferences: preferences,
      accountId: agendaAccountId(),
      database: agendaDatabase,
      ownsDatabase: true,
    );
    agendaMigrator = AgendaLegacyMigrator(
      storage: preferences,
      repository: agendaRepository,
    );
    agendaGuestMerge = AgendaGuestMergePolicy(
      storage: preferences,
      repository: agendaRepository,
    );
    account.addListener(_syncAgendaAccount);
    agenda = AgendaViewModel(agendaRepository);
    // 番茄钟：设置与今日专注数落盘，计时状态只存内存。页面在前台时由页面
    // 提示阶段结束，页面不在时才发系统通知，避免同一件事出现两处提醒。
    pomodoro = PomodoroViewModel(
      LocalPomodoroRepository(preferences),
      onPhaseCompleted: (finished) {
        if (pomodoro.pageVisible) return;
        unawaited(
          notifications.notifyPomodoro(
            focusFinished: finished == PomodoroPhase.focus,
            nextMinutes: finished == PomodoroPhase.focus
                ? pomodoro.breakMinutes
                : pomodoro.focusMinutes,
          ),
        );
      },
    );
    // 提醒排程：逻辑在 AgendaReminderScheduler，平台细节在网关里。
    // 条目任何增删改都会触发一次防抖重排，保证系统里的挂起通知与存档一致。
    agendaReminderScheduler = AgendaReminderScheduler(
      gateway: PluginAgendaReminderGateway(
        notifications: notifications,
        diagnostics: diagnostics,
      ),
    );
    _agendaChangeSubscription = agendaRepository.changes.listen(
      (_) => scheduleAgendaRemindersSoon(),
    );
  }

  /// 当前的日程数据分区：演示 → demo，已登录 → 学号，未登录 → guest。
  String agendaAccountId() => AgendaAccounts.of(
    demoActive: demoSession.active,
    username: account.savedUsername,
  );

  /// 游客日程并入本账号的一次性询问。非空表示「该问这个学号了」，
  /// 由界面弹一次确认框后调用 [mergeGuestAgenda] 或 [dismissGuestMergePrompt]。
  final ValueNotifier<String?> guestMergePrompt = ValueNotifier<String?>(null);

  bool _agendaMigrationStarted = false;
  bool _applyingAgendaAccount = false;

  /// 账号状态变化时切换日程分区，并补做一次旧存档迁移。
  ///
  /// 账号恢复发生在根 ViewModel 的启动流程里，早于任何界面读取日程；
  /// 恢复结束会 `notifyListeners`，迁移因此总能拿到正确的归属分区。
  void _syncAgendaAccount() {
    if (_applyingAgendaAccount) return;
    unawaited(_applyAgendaAccount(agendaAccountId()));
  }

  Future<void> _applyAgendaAccount(String next) async {
    if (_applyingAgendaAccount) return;
    _applyingAgendaAccount = true;
    try {
      final previous = agendaRepository.accountId;
      if (next != previous) {
        await agendaRepository.switchAccount(next);
      }
      // 退出演示：演示分区整档清掉，下次进演示不残留上次的内容。
      if (previous == AgendaAccounts.demo && next != AgendaAccounts.demo) {
        await agendaRepository.wipePartition(AgendaAccounts.demo);
      }
      await ensureAgendaMigration();
      await _maybePromptGuestMerge(next);
      // 分区变了：先撤掉旧分区挂起的提醒，再按新分区重排。
      await agendaReminderScheduler.reset();
      await scheduleAgendaReminders();
    } catch (error, stack) {
      diagnostics.add(
        step: '日程分区切换失败',
        detail: '$error\n$stack',
        isError: true,
      );
    } finally {
      _applyingAgendaAccount = false;
    }
  }

  /// 迁移旧版无分区存档。幂等，可重复调用。
  Future<AgendaLegacyMigrationReport> ensureAgendaMigration() async {
    if (_agendaMigrationStarted) {
      return const AgendaLegacyMigrationReport(
        imported: 0,
        skippedReason: 'already-migrated',
      );
    }
    _agendaMigrationStarted = true;
    final report = await agendaMigrator.run(
      accountId: agendaRepository.accountId,
    );
    if (report.imported > 0 || report.corrupt || report.invalid > 0) {
      diagnostics.add(
        step: '日程旧存档迁移',
        detail:
            '并入 ${report.imported} 条，跳过 ${report.invalid} 条，'
            '整份损坏：${report.corrupt}',
        isError: report.corrupt,
      );
    }
    return report;
  }

  /// 登录正式学号后，若游客分区还有内容且没问过，提示一次是否并入。
  Future<void> _maybePromptGuestMerge(String accountId) async {
    if (await agendaGuestMerge.shouldPrompt(accountId)) {
      guestMergePrompt.value = accountId;
    }
  }

  /// 把游客日程并入 [accountId]。返回并入条数。
  Future<int> mergeGuestAgenda(String accountId) async {
    final merged = await agendaGuestMerge.merge(accountId);
    guestMergePrompt.value = null;
    return merged;
  }

  /// 用户选择「暂不并入」：只记录已询问，游客数据原样保留。
  Future<void> dismissGuestMergePrompt(String accountId) async {
    await agendaGuestMerge.markPrompted(accountId);
    guestMergePrompt.value = null;
  }

  /// 防抖后重排提醒：连续保存多条时只在最后一次之后真正对账。
  void scheduleAgendaRemindersSoon() {
    _agendaScheduleDebounce?.cancel();
    _agendaScheduleDebounce = Timer(
      const Duration(milliseconds: 300),
      () => unawaited(scheduleAgendaReminders()),
    );
  }

  /// 精确闹钟被拒时是否显示引导条。用户点过「知道了」之后不再显示。
  final ValueNotifier<bool> exactAlarmNoticeVisible = ValueNotifier<bool>(
    false,
  );

  static const String _exactAlarmNoticeDismissedKey =
      'agenda_exact_alarm_notice_dismissed';

  /// 立即按当前分区重排提醒。App 回到前台、切换账号、勾选完成后调用。
  Future<void> scheduleAgendaReminders() async {
    try {
      // 排程看的是「接下来七天会发生什么」，重复系列必须先展开成实例。
      final now = DateTime.now();
      final horizon = AgendaEntry.dayOnly(now).add(const Duration(days: 8));
      await agendaReminderScheduler.reschedule(
        agenda.entriesBetween(AgendaEntry.dayOnly(now), horizon),
      );
      await _refreshExactAlarmNotice();
    } catch (error) {
      diagnostics.add(step: '日程提醒排程失败', detail: '$error', isError: true);
    }
  }

  Future<void> _refreshExactAlarmNotice() async {
    final blocked = agendaReminderScheduler.exactAlarmsBlocked.value;
    if (!blocked || !agendaReminderScheduler.isSupported) {
      exactAlarmNoticeVisible.value = false;
      return;
    }
    final preferences = await _preferences.open();
    final dismissed =
        preferences.getBool(_exactAlarmNoticeDismissedKey) ?? false;
    exactAlarmNoticeVisible.value = !dismissed;
  }

  /// 关掉精确闹钟引导条，本机不再提示。
  Future<void> dismissExactAlarmNotice() async {
    exactAlarmNoticeVisible.value = false;
    final preferences = await _preferences.open();
    await preferences.setBool(_exactAlarmNoticeDismissedKey, true);
  }

  /// 跳系统设置申请精确闹钟权限；授权成功后引导条自动消失。
  Future<bool> requestExactAlarmPermission() async {
    final granted = await agendaReminderScheduler.requestExactAlarms();
    if (granted) {
      exactAlarmNoticeVisible.value = false;
      await scheduleAgendaReminders();
    }
    return granted;
  }

  /// 手动跑一次后台同步（设置页「立即检查一次」）。
  ///
  /// 与 WorkManager 触发的那次是**同一套代码**、同一份日志，所以用户不必等
  /// 15 分钟也能验证"后台同步到底能不能跑通"，排查时也能立刻拿到一条运行记录。
  ///
  /// 它复用前台已登录的会话，不额外做别的动作；失败也照常返回 [BackgroundSyncOutcome]，
  /// 不向界面抛异常。
  Future<BackgroundSyncOutcome> runBackgroundSyncNow() {
    if (account.isDemoSession) {
      return Future.value(
        BackgroundSyncOutcome(
          failure: BackgroundSyncFailure.disabled,
          ranAt: DateTime.now(),
          message: '本地演示模式不会运行后台同步',
        ),
      );
    }
    final service = BackgroundSyncService(
      storage: _preferences,
      api: _api,
      account: account,
      alerts: alerts,
      notifications: notifications,
      state: _backgroundSyncState,
      runLog: backgroundSyncRunLog,
      diagnostics: diagnostics,
    );
    return service.run();
  }

  /// 前台按需刷新已记住宿舍的电费摘要。
  ///
  /// 复用后台的每日时段节流：上午 06:00–11:59、晚上 18:00–23:59 各最多一次，
  /// 同一时段已经刷新过就直接跳过，不会因为反复进入个人页频繁请求学校接口。
  Future<void> refreshDormEnergyMemoIfDue() async {
    final hasBoundDorm =
        settingsRepository.dormEnergyMemos.isNotEmpty ||
        (settingsRepository.jiangyinDormRoom?.trim().isNotEmpty ?? false) ||
        settingsRepository.nanjingDormKnown;
    if (!hasBoundDorm) return;
    final refresher = DormEnergyBackgroundRefresher(
      storage: _preferences,
      sessionPersistence: sessionPersistence,
      diagnostics: diagnostics,
    );
    await refresher.refreshIfDue();
    await settingsRepository.reloadDormEnergyMemo();
  }

  Future<void>? _backgroundSyncInitialized;

  /// 等本地状态恢复完成后，初始化 WorkManager 并按当前配置对齐任务。
  ///
  /// 所有触发点（冷启动、回前台、登录变化、设置开关）都走这里，避免在账号
  /// 或设置尚未恢复、WorkManager 尚未初始化时用默认空状态取消任务。
  Future<void> syncBackgroundSchedule() async {
    await root.initialize();
    try {
      await (_backgroundSyncInitialized ??= initializeBackgroundSync());
      await backgroundSyncController.sync();
    } catch (error) {
      _backgroundSyncInitialized = null;
      diagnostics.addAction(
        '后台周期任务注册失败',
        detail: error.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    }
  }

  /// 后台同步写回磁盘后，把最新的考试 / 成绩读回内存。
  ///
  /// 后台任务跑在**另一个 isolate** 里，它更新的是磁盘上的 `exam_entries` /
  /// `score_entries`；前台进程被压在后台时内存里的副本并不会自动跟着变。
  /// 回到前台时调一次，用户看到的就是最新的——顺带触发考试 / 成绩仓库的
  /// 通知，提醒检查（弹窗）也就跟着跑一遍。
  ///
  /// 只读本地、不联网；首次调用没有可比对的时间戳，直接记基线不做事。
  Future<void> restoreRemoteCachesIfUpdatedByBackground() async {
    // 电费摘要是后台直接写 prefs 的，前台内存里的 settings 不会自动收到；
    // 回前台时先读一次，应用中心卡片才不会停在旧余额。
    await settingsRepository.reloadDormEnergyMemo();
    final snapshot = await _backgroundSyncState.read();
    final examSynced = snapshot.lastExamSyncAt;
    final scoreSynced = snapshot.lastScoreSyncAt;
    final loadedExam = _lastLoadedExamSyncAt;
    final loadedScore = _lastLoadedScoreSyncAt;
    _lastLoadedExamSyncAt = examSynced ?? loadedExam;
    _lastLoadedScoreSyncAt = scoreSynced ?? loadedScore;
    if (loadedExam != null &&
        backgroundSyncWroteNewerData(loadedExam, examSynced)) {
      await examsRepository.restore();
    }
    if (loadedScore != null &&
        backgroundSyncWroteNewerData(loadedScore, scoreSynced)) {
      await scoresRepository.restore();
    }
  }

  late final AboutViewModel about;

  /// 存储与清理：统计并清理各类缓存与临时文件。
  late final StorageCleanupService storageCleanup;
  late final LinksViewModel links;

  /// 常用链接表（云端 JSON + 内置兜底）。
  late final CommonLinksRepository commonLinks;

  /// 感谢名单（云端 JSON + 内置兜底），供「感谢名单」页渲染。
  late final CreditsRepository credits;

  /// 导师目录（研究生院公开页面，七天缓存）。
  late final MentorDirectoryRepository mentorDirectory;

  /// 学院导师名单与导师档案（校内受防护站点，七天缓存）。
  late final MentorRosterRepository mentorRoster;

  /// 更新提示与公告。
  late final NoticeViewModel notices;

  /// 开发模式：打开后忽略云端功能开关，仅本次运行有效。
  late final DevModeService devMode;

  /// 云端功能开关（审核中 / 灰度功能的远程启停，默认全关）。
  late final FeatureFlagRepository featureFlags;

  /// 隐藏的构建信息读取（长按应用页「设置」卡片触发）。
  late final BuildInfoService buildInfo;
  late final DiagnosticLog diagnostics;
  late final DiagnosticAlertCenter alertCenter;

  /// 设备时钟校准：以 CDN 响应头的 `Date` 为权威时间，公告的投放时间窗据此判断。
  late final ServerClock serverClock;
  late final NjustJwcService _api;
  late final DemoSession demoSession;

  /// 落盘的会话 Cookie（教务登录态），研讨室换 WebVPN 门票时也要用。
  late final SessionPersistence sessionPersistence;
  late final PreferencesService _preferences;
  late final BackgroundSyncStateStore _backgroundSyncState;

  /// 后台同步的运行记录（最近若干次），设置页可查看。
  late final BackgroundSyncRunLog backgroundSyncRunLog;

  /// 前台最后一次把考试 / 成绩存档读进内存的时间（用于与后台同步比对）。
  DateTime? _lastLoadedExamSyncAt;
  DateTime? _lastLoadedScoreSyncAt;
  late final AccountRepository account;

  /// 梨课程账号中心：学籍认证服务会话、用户中心官方令牌、站内独立密码。
  late final AccountCenterController accountCenter;
  late final ScheduleRepository scheduleRepository;
  late final ScoresRepository scoresRepository;
  late final EvaluationCompletionStore evaluationCompletions;
  late final FeatureGuideStore featureGuides;
  late final ExamsRepository examsRepository;
  late final SessionActions session;
  late final SettingsRepository settingsRepository;

  /// 桌面小组件的数据同步（把课表展开成日期 → 课程写入本地）。
  late final TodayWidgetSync todayWidget;

  /// Android 状态栏 / 锁屏课程实时通知。
  late final CourseNotificationSync courseNotification;

  /// 「下周课表变化」提醒（判定 + 指纹去重 + 通知）。
  late final CourseWeekChangeReminder weekChangeReminder;

  /// 考试 / 成绩的新增提醒（判定 + 已读去重）。
  late final ExamScoreAlertService alerts;

  /// 系统通知（考试安排、成绩出分）。
  late final AppNotificationService notifications;

  /// 后台周期任务的注册 / 取消（按设置与登录态对齐）。
  late final BackgroundSyncController backgroundSyncController;

  /// 学期开学日期的云端同步：保存开关、云端校历缓存与用户已经做过的决定。
  late final SemesterSyncRepository semesterSyncRepository;
  late final ClassroomRepository classrooms;

  /// 教室课表：整楼整周课表的请求与缓存。
  late final ClassroomScheduleRepository classroomScheduleRepository;

  /// 教师名单缓存与两条查询通路（找教师课表 / 蹭课查询）。
  late final TeacherScheduleRepository teacherScheduleRepository;

  /// 课程号 → 任课教师对照（成绩页用它把教师补上）。
  late final CourseTeacherRepository courseTeachers;
  late final AppViewModel root;
  late final LoginViewModel login;
  late final ScheduleViewModel schedule;
  late final ScoresViewModel scores;

  /// 教学评价页状态：分类、任务、表单、草稿与提交。
  late final EvaluationViewModel evaluation;

  /// 成绩学分页的模拟成绩存档（与真实成绩完全独立）。
  late final ScoreSimulationRepository scoreSimulationRepository;

  /// 选修课分类表（课程号 / 课程名 → 类别）。
  late final CourseCategoryService courseCategories;

  /// 课程总库镜像：按课程编号读取课程大纲。
  late final CourseOutlineService courseOutlines;

  /// 官方大纲优先读取；失败时由页面回退到 [courseOutlines]。
  late final OfficialCourseOutlineService officialCourseOutlines;

  /// 选课情况汇总（选修课按类别统计）。
  late final CourseSelectionViewModel courseSelection;

  late final ExamsViewModel exams;
  late final CustomCoursesViewModel customCourses;
  late final SettingsViewModel settings;

  /// 开学日期的云端同步。
  late final SemesterSyncViewModel semesterSync;
  late final BackgroundSettingsViewModel backgroundSettings;
  late final AppsViewModel apps;
  late final JwcNoticesRepository jwcNotices;
  late final EmploymentRepository employment;
  late final FreeClassroomsViewModel freeClassrooms;

  /// 教室课表（按教学楼整楼查询，点教室看整周）。
  late final ClassroomScheduleViewModel classroomSchedule;

  /// 教师课表查询（按教师姓名；教务下拉不提供工号）。
  late final TeacherScheduleViewModel teacherSchedule;

  /// 课程查询（按课程名 / 院系 / 课程属性）。
  late final CourseLocationViewModel courseLocation;

  /// 凭据管理器：CASTGC / Cookie / ST 的本机状态、日志与手动更新。
  late final CredentialManagerViewModel credentialManager;

  /// 网络可达性诊断（单独页面，主动检测梨课程依赖的服务、端口与凭据链路）。
  late final NetworkDiagnosticViewModel networkDiagnostic;

  /// 网络连接方式设置页里的通道自检。
  late final NetworkChannelViewModel networkChannel;

  /// 失物招领（ehall 微应用 swzlxt，只读）。
  late final LostFoundViewModel lostFound;

  /// 师生服务平台（ehall 微应用 zxzxapp，在线咨询）。
  late final ZxzxConsultViewModel zxzxConsult;

  /// 日程与待办的本地存档。
  late final AgendaRepository agendaRepository;

  /// 日程与待办的界面状态（日程页与课表单日视图共用）。
  late final AgendaViewModel agenda;

  /// 番茄钟的计时状态与设置。
  late final PomodoroViewModel pomodoro;

  /// 上一次同步到网络层的通道，避免无关设置变更也重置通道状态。
  NetworkChannel _syncedChannel = NetworkChannel.direct;

  /// 处理授权回调：校验后换票，并把结果落到账号中心。
  ///
  /// 参数已在取走时从地址栏抹掉。带错误时只记原因；带 code 时交给控制器校验
  /// `state` 并换票，`state` 不符会被控制器拒绝，这里不重复判断。
  Future<void> _completeOAuthCallback(
    AccountCenterController accountCenter,
    OAuthCallbackParams callback,
  ) async {
    if (callback.error.isNotEmpty) {
      accountCenter.recordAuthorizationError(callback.error);
      return;
    }
    if (callback.code.isEmpty) {
      accountCenter.recordAuthorizationError('invalid_callback');
      return;
    }
    await accountCenter.completeUserCenterLogin(
      code: callback.code,
      state: callback.state,
    );
  }

  /// 设置里的网络通道变化时同步到网络层。
  void _syncWebVpnChannel() {
    final channel = settingsRepository.networkChannel;
    // 设置对象几乎每个开关都会 notify；通道没变时不要动网络层的进程级记录，
    // 否则「自动模式已判定直连不可用」会被反复清掉，每次都先白撞一次直连。
    if (channel == _syncedChannel) return;
    _syncedChannel = channel;
    WebVpnChannel.configure(channel);
    // 换了通道，「按旧设置测出来」的结论就不成立了。
    networkChannel.clearReport();
  }

  /// 凭据管理器手动更新：用保存的账号重新走统一身份认证，换取新的 CASTGC，
  /// 再签发并校验一张 ehall 专用 ST。原文全程不离开服务层。
  Future<CredentialRefreshOutcome> _refreshCasCredentials() async {
    if (account.isDemoSession) {
      return const CredentialRefreshOutcome(
        success: false,
        message: '演示模式无需更新',
      );
    }
    final username = account.savedUsername?.trim() ?? '';
    final password = account.savedPassword ?? '';
    if (username.isEmpty) {
      return const CredentialRefreshOutcome(success: false, message: '请先登录');
    }
    if (password.isEmpty) {
      return const CredentialRefreshOutcome(
        success: false,
        message: '需要重新登录后更新',
      );
    }
    try {
      final loggedIn = await _api.login(
        username: username,
        password: password,
        isGraduateAccount: account.savedIsGraduateAccount,
        forceFreshAuth: true,
      );
      if (!loggedIn) {
        return const CredentialRefreshOutcome(
          success: false,
          message: '更新失败：认证未通过',
        );
      }
      account.markSessionRestored();
      final probe = await _api.probeServiceTicket();
      if (probe.valid) {
        return const CredentialRefreshOutcome(success: true, message: '已更新');
      }
      if (probe.skipped) {
        return const CredentialRefreshOutcome(
          success: true,
          message: 'CASTGC 已更新',
        );
      }
      return CredentialRefreshOutcome(
        success: false,
        message: 'CASTGC 已更新，ST 校验失败',
      );
    } catch (error) {
      return CredentialRefreshOutcome(
        success: false,
        message: '更新失败：${error.runtimeType}',
      );
    }
  }

  /// 旧存档迁移器。账号恢复完成后由 [ensureAgendaMigration] 调一次。
  late final AgendaLegacyMigrator agendaMigrator;

  /// 游客日程并入本账号的判定策略。
  late final AgendaGuestMergePolicy agendaGuestMerge;

  /// 日程提醒排程器。
  late final AgendaReminderScheduler agendaReminderScheduler;

  StreamSubscription<void>? _agendaChangeSubscription;
  Timer? _agendaScheduleDebounce;
  void dispose() {
    settingsRepository.removeListener(_syncWebVpnChannel);
    root.dispose();
    login.dispose();
    schedule.dispose();
    scores.dispose();
    evaluation.dispose();
    courseSelection.dispose();
    exams.dispose();
    customCourses.dispose();
    settings.dispose();
    semesterSync.dispose();
    backgroundSettings.dispose();
    apps.dispose();
    jwcNotices.dispose();
    freeClassrooms.dispose();
    classroomSchedule.dispose();
    teacherSchedule.dispose();
    courseLocation.dispose();
    networkDiagnostic.dispose();
    credentialManager.dispose();
    networkChannel.dispose();
    lostFound.dispose();
    zxzxConsult.dispose();
    agenda.dispose();
    pomodoro.dispose();
    about.dispose();
    notices.dispose();
    todayWidget.dispose();
    courseNotification.dispose();
    weekChangeReminder.dispose();
    session.dispose();
    account.dispose();
    accountCenter.dispose();
    scheduleRepository.dispose();
    scoresRepository.dispose();
    examsRepository.dispose();
    settingsRepository.dispose();
    _agendaScheduleDebounce?.cancel();
    _agendaChangeSubscription?.cancel();
    agendaReminderScheduler.dispose();
    agendaRepository.dispose();
    teacherScheduleRepository.dispose();
    semesterSyncRepository.dispose();
    diagnostics.dispose();
    alertCenter.dispose();
    serverClock.dispose();
    // 只是退出进程，保留本地会话以便下次冷启动免登录。
    _api.clearSession(clearPersisted: false);
  }
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.dependencies, required super.child});
  final AppDependencies dependencies;

  static AppDependencies of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.dependencies;

  /// 同 [of]，但树中没有 [AppScope] 时返回 null。
  ///
  /// 用于「记一条诊断日志」这类**副作用**：诊断只是旁路信息，
  /// 不该因为它缺失就让用户操作（保存图片、下拉刷新）失败。
  /// 真正的业务依赖仍应使用 [of]，以便尽早暴露装配错误。
  static AppDependencies? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()?.dependencies;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      dependencies != oldWidget.dependencies;
}
