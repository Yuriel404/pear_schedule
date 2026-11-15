import 'dart:typed_data';

import '../data/course_color_palette.dart';
import '../models/cet_score_entry.dart';
import '../models/classroom_course_entry.dart';
import '../models/course_block_data.dart';
import '../models/course_category_catalog.dart';
import '../models/course_location_entry.dart';
import '../models/course_location_filter.dart';
import '../models/course_outline.dart';
import '../models/department_ref.dart';
import '../models/ehall2_personal_data.dart';
import '../models/exam_entry.dart';
import '../models/free_classroom_entry.dart';
import '../models/lost_found_item.dart';
import '../models/schedule_result.dart';
import '../models/score_entry.dart';
import '../models/teacher_course_entry.dart';
import '../models/teacher_directory.dart';
import '../models/teacher_ref.dart';
import '../models/zxzx_consult.dart';
import 'demo_session.dart';

/// 演示账号使用的确定性数据。
///
/// 这里不发起任何网络请求，也不接收真实账号数据。时间相关的考试与提醒会围绕
/// 当前日期生成，因此审核员每次打开都能看到接近“正在使用”的状态。
class DemoData {
  const DemoData._();

  static ScheduleResult schedule(DemoSession session, {String? semesterName}) {
    final term = (semesterName?.trim().isNotEmpty ?? false)
        ? semesterName!.trim()
        : session.semesterName;
    final weeks = List<int>.generate(16, (index) => index + 1);
    final oddWeeks = weeks.where((week) => week.isOdd).toList(growable: false);
    final evenWeeks = weeks
        .where((week) => week.isEven)
        .toList(growable: false);

    final seeds = [
      _course(
        title: '高等数学',
        location: '第二教学楼 201',
        teacher: '张明',
        courseCode: '11210101',
        credit: '5.0',
        dayIndex: 0,
        startSection: 0,
        sectionCount: 2,
        colorIndex: 0,
        weeks: weeks,
        note: '第 4 周随堂测验',
      ),
      _course(
        title: '大学物理',
        location: '第三教学楼 305',
        teacher: '李珊',
        courseCode: '11210203',
        credit: '4.0',
        dayIndex: 0,
        startSection: 2,
        sectionCount: 3,
        colorIndex: 1,
        weeks: weeks,
      ),
      _course(
        title: '数据结构',
        location: '计算机楼 A402',
        teacher: '王磊',
        courseCode: '11620301',
        credit: '4.0',
        dayIndex: 1,
        startSection: 0,
        sectionCount: 3,
        colorIndex: 2,
        weeks: weeks,
        weekNotes: {8: '实验课在 B106'},
      ),
      _course(
        title: '大学英语',
        location: '第四教学楼 108',
        teacher: '陈悦',
        courseCode: '10910102',
        credit: '2.0',
        dayIndex: 1,
        startSection: 5,
        sectionCount: 2,
        colorIndex: 3,
        weeks: weeks,
      ),
      _course(
        title: '体育',
        location: '南区体育场',
        teacher: '周强',
        courseCode: '11410001',
        credit: '1.0',
        dayIndex: 2,
        startSection: 2,
        sectionCount: 2,
        colorIndex: 4,
        weeks: oddWeeks,
      ),
      _course(
        title: '形势与政策',
        location: '第一教学楼 302',
        teacher: '刘宁',
        courseCode: '12100101',
        credit: '0.5',
        dayIndex: 2,
        startSection: 7,
        sectionCount: 2,
        colorIndex: 5,
        weeks: evenWeeks,
      ),
      _course(
        title: '大学化学',
        location: '化工楼 C210',
        teacher: '赵文',
        courseCode: '11310201',
        credit: '3.0',
        dayIndex: 3,
        startSection: 0,
        sectionCount: 2,
        colorIndex: 6,
        weeks: weeks,
      ),
      _course(
        title: 'Python 实验',
        location: '计算机楼 B106',
        teacher: '孙浩',
        courseCode: '11620311',
        credit: '1.0',
        dayIndex: 3,
        startSection: 5,
        sectionCount: 3,
        colorIndex: 7,
        weeks: weeks,
      ),
      _course(
        title: '创新创业基础',
        location: '在线教学平台',
        teacher: '许敏',
        courseCode: '13000102',
        credit: '1.0',
        dayIndex: 4,
        startSection: 2,
        sectionCount: 2,
        colorIndex: 8,
        weeks: weeks,
      ),
      _course(
        title: '学术写作',
        location: '图书馆报告厅',
        teacher: '何清',
        courseCode: '10920105',
        credit: '1.0',
        dayIndex: 4,
        startSection: 5,
        sectionCount: 2,
        colorIndex: 9,
        weeks: weeks,
      ),
    ];
    final courses = [
      for (final seed in seeds)
        CourseBlockData(
          id: 'demo-${seed.courseCode}-${seed.dayIndex}-${seed.startSection}',
          title: seed.title,
          note: seed.note,
          weekNotes: seed.weekNotes,
          location: seed.location,
          teacher: seed.teacher,
          courseCode: seed.courseCode,
          credit: seed.credit,
          dayIndex: seed.dayIndex,
          startSection: seed.startSection,
          sectionCount: seed.sectionCount,
          color:
              courseColorPalette[seed.colorIndex % courseColorPalette.length],
          activeWeeks: seed.weeks,
        ),
    ];

    return ScheduleResult(
      studentName: DemoSession.studentName,
      semesterName: term,
      courses: courses,
      semesterNames: [session.semesterName],
      courseTeachers: {
        for (final course in courses) course.courseCode: course.teacher,
      },
    );
  }

  static List<ScoreEntry> scores(DemoSession session) {
    final current = session.semesterName;
    final date = session.now;
    final previous = _previousSemester(current, date);
    return [
      _score(current, '11210101', '高等数学', '91', '5.0', '考试', '必修', '张明'),
      _score(current, '11210203', '大学物理', '86', '4.0', '考试', '必修', '李珊'),
      _score(current, '11620301', '数据结构', '93', '4.0', '考试', '必修', '王磊'),
      _score(current, '10910102', '大学英语', '良+', '2.0', '考查', '必修', '陈悦'),
      _score(current, '11410001', '体育', '优', '1.0', '考查', '必修', '周强'),
      _score(current, '12100101', '形势与政策', '通过', '0.5', '考查', '必修', '刘宁'),
      _score(previous, '11210100', '线性代数', '88', '3.0', '考试', '必修', '张明'),
      _score(previous, '11620102', '程序设计基础', '95', '4.0', '考试', '必修', '孙浩'),
      _score(previous, '10910101', '大学英语（一）', '82', '2.0', '考试', '必修', '陈悦'),
      _score(previous, '11310101', '无机化学', '79', '3.0', '考试', '必修', '赵文'),
    ];
  }

  static const CetScoreEntry cetScore = CetScoreEntry(
    examName: '大学英语六级考试',
    examLevel: 'CET-6',
    totalScore: 538,
    examDate: '2026-06-13',
  );

  static List<ExamEntry> exams(DemoSession session) {
    final term = session.semesterName;
    final first = session.now.add(const Duration(days: 4));
    final second = session.now.add(const Duration(days: 9));
    final third = session.now.add(const Duration(days: 16));
    return [
      ExamEntry(
        semester: term,
        courseCode: '11210101',
        courseName: '高等数学',
        examTime: '${_date(first)} 09:00~11:00',
        examRoom: '第二教学楼 201',
        seatNumber: '18',
      ),
      ExamEntry(
        semester: term,
        courseCode: '11620301',
        courseName: '数据结构',
        examTime: '${_date(second)} 14:00~16:00',
        examRoom: '计算机楼 A402',
        seatNumber: '26',
      ),
      ExamEntry(
        semester: term,
        courseCode: '11210203',
        courseName: '大学物理',
        examTime: '${_date(third)} 09:00~11:00',
        examRoom: '第三教学楼 305',
        seatNumber: '09',
      ),
    ];
  }

  static List<ClassroomBuilding> classroomBuildings(String campusCode) {
    if (campusCode == '02') {
      return const [
        ClassroomBuilding(id: 'java', name: '江阴第一教学楼'),
        ClassroomBuilding(id: 'javy', name: '江阴实验楼'),
      ];
    }
    return const [
      ClassroomBuilding(id: 'e1', name: '第一教学楼'),
      ClassroomBuilding(id: 'e2', name: '第二教学楼'),
      ClassroomBuilding(id: 'e3', name: '第三教学楼'),
      ClassroomBuilding(id: 'e4', name: '第四教学楼'),
    ];
  }

  static List<FreeClassroomEntry> freeClassrooms() {
    return const [
      FreeClassroomEntry(
        roomId: 'nj-e2-201',
        roomName: '第二教学楼 201',
        freeSections: ['1', '2', '3', '6', '7', '8', '9', '10'],
        capacity: 120,
        borrowedCount: 42,
      ),
      FreeClassroomEntry(
        roomId: 'nj-e3-108',
        roomName: '第三教学楼 108',
        freeSections: ['1', '2', '3', '4', '5', '8', '9', '10'],
        capacity: 80,
        borrowedCount: 18,
      ),
      FreeClassroomEntry(
        roomId: 'nj-e4-305',
        roomName: '第四教学楼 305',
        freeSections: ['1', '2', '6', '7', '8', '9', '10', '11', '12', '13'],
        capacity: 160,
        borrowedCount: 67,
      ),
    ];
  }

  static List<ClassroomCourseEntry> classroomSchedule({
    required String buildingId,
    required int week,
  }) {
    final room = switch (buildingId) {
      'e2' => '第二教学楼 201',
      'e3' => '第三教学楼 305',
      'e4' => '第四教学楼 108',
      _ => '第一教学楼 302',
    };
    return [
      ClassroomCourseEntry(
        roomName: room,
        courseName: '高等数学',
        teacher: '张明',
        weeksText: '1-16周',
        classNames: const ['92210101', '92210102'],
        dayIndex: 0,
        sectionGroupIndex: 0,
      ),
      ClassroomCourseEntry(
        roomName: room,
        courseName: '大学物理',
        teacher: '李珊',
        weeksText: '1-$week周',
        classNames: const ['92210201'],
        dayIndex: 2,
        sectionGroupIndex: 1,
      ),
      ClassroomCourseEntry(
        roomName: room,
        courseName: '数据结构',
        teacher: '王磊',
        weeksText: '3-16周',
        classNames: const ['92320301'],
        dayIndex: 3,
        sectionGroupIndex: 2,
      ),
    ];
  }

  static const TeacherDirectory teacherDirectory = TeacherDirectory(
    teachers: [
      TeacherRef(id: 'demo-zhang', name: '张明', departmentCode: '001'),
      TeacherRef(id: 'demo-li', name: '李珊', departmentCode: '002'),
      TeacherRef(id: 'demo-wang', name: '王磊', departmentCode: '003'),
      TeacherRef(id: 'demo-chen', name: '陈悦', departmentCode: '004'),
    ],
    departments: [
      DepartmentRef(code: '001', name: '数学与统计学院'),
      DepartmentRef(code: '002', name: '物理学院'),
      DepartmentRef(code: '003', name: '计算机科学与工程学院'),
      DepartmentRef(code: '004', name: '外国语学院'),
    ],
  );

  static List<TeacherCourseEntry> teacherSchedule(String teacherId) {
    final isWang = teacherId == 'demo-wang';
    return [
      TeacherCourseEntry(
        serialNo: '1',
        className: isWang ? '92320301,92320302' : '92210101',
        capacity: '120',
        courseCode: isWang ? '11620301' : '11210101',
        courseName: isWang ? '数据结构' : '高等数学',
        teacher: isWang ? '王磊' : '张明',
        department: isWang ? '003' : '001',
        timeCode: isWang ? '1080910' : '10102',
        location: isWang ? '计算机楼 A402' : '第二教学楼 201',
        weeksText: '1-16',
        oddEvenText: '全周',
        groupName: '',
      ),
      TeacherCourseEntry(
        serialNo: '2',
        className: isWang ? '92320303' : '92210102',
        capacity: '80',
        courseCode: isWang ? '11620311' : '11210101',
        courseName: isWang ? 'Python 实验' : '高等数学',
        teacher: isWang ? '王磊' : '张明',
        department: isWang ? '003' : '001',
        timeCode: isWang ? '40507' : '3080910',
        location: isWang ? '计算机楼 B106' : '第二教学楼 201',
        weeksText: '2-16',
        oddEvenText: '全周',
        groupName: '',
      ),
    ];
  }

  static const CourseLocationFilterOptions courseFilterOptions =
      CourseLocationFilterOptions(
        teachingDepartments: [
          CourseFilterOption(value: '001', label: '数学与统计学院'),
          CourseFilterOption(value: '002', label: '物理学院'),
          CourseFilterOption(value: '003', label: '计算机科学与工程学院'),
        ],
        offeringDepartments: [
          CourseFilterOption(value: '001', label: '数学与统计学院'),
          CourseFilterOption(value: '003', label: '计算机科学与工程学院'),
        ],
        courseProperties: [
          CourseFilterOption(value: 'bx', label: '必修'),
          CourseFilterOption(value: 'xx', label: '选修'),
          CourseFilterOption(value: 'sy', label: '实验'),
        ],
      );

  static CourseCategoryCatalog get courseCategories =>
      CourseCategoryCatalog.tryParse([
        {
          'course_code': '13000102',
          'course_name': '创新创业基础',
          'category': '通识选修',
        },
        {'course_code': '10920105', 'course_name': '学术写作', 'category': '通识选修'},
        {
          'course_code': '11620311',
          'course_name': 'Python 实验',
          'category': '专业选修',
        },
      ])!;

  static List<CourseLocationEntry> courseLocations(String keyword) {
    final all = [
      const CourseLocationEntry(
        courseName: '高等数学',
        classNames: ['92210101', '92210102'],
        teacher: '张明',
        location: '第二教学楼 201',
        weeksText: '1-16周',
        dayIndex: 0,
        sectionGroupIndex: 0,
      ),
      const CourseLocationEntry(
        courseName: '大学物理',
        classNames: ['92210201'],
        teacher: '李珊',
        location: '第三教学楼 305',
        weeksText: '1-16周',
        dayIndex: 0,
        sectionGroupIndex: 1,
      ),
      const CourseLocationEntry(
        courseName: '数据结构',
        classNames: ['92320301', '92320302'],
        teacher: '王磊',
        location: '计算机楼 A402',
        weeksText: '1-16周',
        dayIndex: 1,
        sectionGroupIndex: 0,
      ),
      const CourseLocationEntry(
        courseName: 'Python 实验',
        classNames: ['92320301'],
        teacher: '孙浩',
        location: '计算机楼 B106',
        weeksText: '2-16周',
        dayIndex: 3,
        sectionGroupIndex: 2,
      ),
    ];
    final query = keyword.trim();
    if (query.isEmpty) return all;
    return all
        .where(
          (entry) =>
              entry.courseName.contains(query) ||
              entry.teacher.contains(query) ||
              entry.location.contains(query),
        )
        .toList(growable: false);
  }

  static const List<Ehall2PersonalDataItem> personalData = [
    Ehall2PersonalDataItem(
      wid: '1',
      title: '校园一卡通',
      mainInfo: '余额 86.40 元',
      subInfo: '演示数据，更新于 2026-11-15 08:30',
    ),
    Ehall2PersonalDataItem(
      wid: '2',
      title: '网络计费',
      mainInfo: '本月已用 38.2 GB',
      subInfo: '校园网账户余额 24.00 元',
    ),
    Ehall2PersonalDataItem(
      wid: '3',
      title: '图书馆',
      mainInfo: '当前可借 12 册',
      subInfo: '在借 1 册，暂无超期',
    ),
    Ehall2PersonalDataItem(
      wid: '4',
      title: '邮箱',
      mainInfo: '未读 3 封',
      subInfo: 'demo@njust.edu.cn',
      extraInfo: 'demo@njust.edu.cn',
    ),
  ];

  static List<LostFoundItem> lostFoundItems(
    DemoSession session,
    LostFoundType type,
  ) {
    final isFound = type == LostFoundType.found;
    return [
      LostFoundItem(
        wid: isFound ? 'demo-found-1' : 'demo-lost-1',
        title: isFound ? '拾到一张校园卡' : '遗失一把黑色雨伞',
        description: isFound
            ? '在第二教学楼大厅拾到，卡面姓名已做遮挡，请联系认领。'
            : '可能在图书馆到第四教学楼之间遗失，伞柄有白色标记。',
        publishedAt: _timestamp(session.now.subtract(const Duration(hours: 3))),
        categoryCode: isFound ? 'WP_YKT' : 'WP_QT',
        index: 1,
        ownerId: DemoSession.studentId,
      ),
      LostFoundItem(
        wid: isFound ? 'demo-found-2' : 'demo-lost-2',
        title: isFound ? '拾到无线耳机充电盒' : '遗失学生证',
        description: isFound
            ? '在图书馆三楼自习区拾到，请说明外观特征后领取。'
            : '学生证夹在透明卡套中，如有人看到请联系。',
        publishedAt: _timestamp(session.now.subtract(const Duration(days: 1))),
        categoryCode: isFound ? 'WP_DZSM' : 'WP_XSZ',
        index: 2,
        ownerId: 'other-demo-user',
      ),
    ];
  }

  static LostFoundDetail lostFoundDetail(
    DemoSession session,
    String wid,
    LostFoundType type,
  ) {
    final item = lostFoundItems(session, type).firstWhere(
      (entry) => entry.wid == wid,
      orElse: () => lostFoundItems(session, type).first,
    );
    return LostFoundDetail(
      wid: item.wid,
      title: item.title,
      description: item.description,
      publishedAt: item.publishedAt,
      categoryLabel: item.categoryLabel,
      contactName: DemoSession.studentName,
      contactPhone: '13800000000',
      contactTypeLabel: '手机',
      pickupPlace: '线下联系自取',
      categoryCode: item.categoryCode,
      contactTypeCode: 'LXFS_SJ',
      status: item.status,
      ownerId: item.ownerId,
    );
  }

  static const List<ZxzxZone> consultZones = [
    ZxzxZone(wid: 'zone-study', name: '教务处'),
    ZxzxZone(wid: 'zone-life', name: '后勤服务中心'),
    ZxzxZone(wid: 'zone-it', name: '信息化建设与管理处'),
  ];

  static const List<ZxzxConsultType> consultTypes = [
    ZxzxConsultType(wid: 'type-consult', name: '咨询'),
    ZxzxConsultType(wid: 'type-suggest', name: '建议'),
    ZxzxConsultType(wid: 'type-complaint', name: '投诉'),
  ];

  static List<ZxzxConsultItem> consultItems(DemoSession session) {
    final base = session.now.subtract(const Duration(days: 2));
    return [
      ZxzxConsultItem(
        wid: 'demo-consult-1',
        title: '教学楼饮水机维修建议',
        content: '第二教学楼三层饮水机连续两天无法加热，希望安排检修。',
        asker: DemoSession.studentName,
        askerId: DemoSession.studentId,
        askedAt: _timestamp(base),
        state: '已回复',
        zoneName: '后勤服务中心',
        zoneId: 'zone-life',
        typeId: 'type-suggest',
        typeName: '建议',
        replyContent: '已收到反馈，维修人员将在两个工作日内完成检查。',
        replier: '服务大厅',
        replierId: 'demo-staff',
        repliedAt: _timestamp(base.add(const Duration(hours: 5))),
      ),
      ZxzxConsultItem(
        wid: 'demo-consult-2',
        title: '关于选课系统拥堵的投诉',
        content: '选课开放首日页面长时间无法加载，希望优化高峰时段容量。',
        asker: DemoSession.studentName,
        askerId: DemoSession.studentId,
        askedAt: _timestamp(base.subtract(const Duration(days: 3))),
        state: '处理中',
        zoneName: '教务处',
        zoneId: 'zone-study',
        typeId: 'type-complaint',
        typeName: '投诉',
        replyContent: '',
        replier: '',
        repliedAt: '',
      ),
      ZxzxConsultItem(
        wid: 'demo-consult-3',
        title: '校园网认证页面偶发超时',
        content: '晚间连接校园网时认证页面偶尔超时，切换网络后恢复。',
        asker: '另一位同学',
        askerId: '923000000',
        askedAt: _timestamp(base.subtract(const Duration(days: 6))),
        state: '已回复',
        zoneName: '信息化建设与管理处',
        zoneId: 'zone-it',
        typeId: 'type-consult',
        typeName: '咨询',
        replyContent: '已记录具体时段，正在排查认证网关负载。',
        replier: '网络服务台',
        replierId: 'demo-network',
        repliedAt: _timestamp(base.subtract(const Duration(days: 5))),
      ),
    ];
  }

  static ZxzxConsultDetail? consultDetail(DemoSession session, String wid) {
    final items = consultItems(session);
    final item = items.firstWhere(
      (entry) => entry.wid == wid,
      orElse: () => items.first,
    );
    return ZxzxConsultDetail(
      item: item,
      replies: item.replyContent.isEmpty
          ? const []
          : [
              ZxzxReply(
                replier: item.replier,
                replierId: item.replierId,
                repliedAt: item.repliedAt,
                content: item.replyContent,
                zoneName: item.zoneName,
              ),
            ],
    );
  }

  static CourseOutlineData courseOutline(
    String rawCode, {
    required bool isOfficial,
  }) {
    final code = rawCode.trim().isEmpty ? '11210101' : rawCode.trim();
    final name = switch (code) {
      '11210203' => '大学物理',
      '11620301' => '数据结构',
      '10910102' => '大学英语',
      '11410001' => '体育',
      '12100101' => '形势与政策',
      '11310201' => '大学化学',
      '11620311' => 'Python 实验',
      '13000102' => '创新创业基础',
      '10920105' => '学术写作',
      _ => '高等数学',
    };
    return CourseOutlineData(
      code: code,
      slug: 'demo-$code',
      name: name,
      nameEn: name == '高等数学' ? 'Advanced Mathematics' : 'Demo Course',
      credit: '4.0',
      department: '演示学院',
      active: true,
      hasOriginal: true,
      source: isOfficial ? '本地演示官方大纲' : '本地演示镜像',
      isOfficial: isOfficial,
      sequence: 1,
      outline: const CourseOutlineDetails(
        version: '2026 版',
        language: '中文',
        category: '公共基础课',
        teacher: '演示教师',
        reviewer: '演示审核教师',
        totalHours: '64',
        lectureHours: '56',
        labHours: '8',
        pcHours: '0',
        examType: '闭卷考试',
        gradeMode: '百分制',
        isSkill: '否',
        examWeight: '70%',
        goals: ['掌握课程核心概念与基本方法。', '能够把课堂知识应用到典型问题中。', '形成规范表达、独立分析和协作解决问题的能力。'],
        intro: '这是一份仅用于界面审核的本地课程大纲，不会请求学校服务器。',
        objectives: '通过课堂讲授、案例分析与实践任务，完成课程知识体系的建立。',
        contents: '课程内容包括基础概念、典型方法、综合案例与实践环节。',
        ideology: '',
      ),
      chapters: const [
        CourseOutlineChapter(
          number: '第一章',
          title: '课程导论',
          ideology: '理解专业学习与社会责任之间的联系。',
          hours: CourseOutlineHours(lecture: '8', lab: '0', total: '8'),
        ),
        CourseOutlineChapter(
          number: '第二章',
          title: '基础方法',
          ideology: '培养严谨求实的学习态度。',
          hours: CourseOutlineHours(lecture: '16', lab: '2', total: '18'),
        ),
        CourseOutlineChapter(
          number: '第三章',
          title: '综合应用',
          ideology: '强化团队协作与创新意识。',
          hours: CourseOutlineHours(lecture: '18', lab: '6', total: '24'),
        ),
      ],
      books: const [
        CourseOutlineBook(
          title: '课程教材（演示）',
          editor: '演示教研室',
          isbn: '978-7-0000-0000-0',
          press: '演示出版社',
          year: '2026',
        ),
      ],
      labs: const [
        CourseOutlineLab({
          'name': '综合实验',
          'hours': '8',
          'requirement': '完成实验报告并进行课堂展示。',
        }),
      ],
    );
  }

  /// 供附件组件使用的空值；演示模式不下载图片，避免任何外部请求。
  static const Uint8List? noImage = null;

  static _CourseSeed _course({
    required String title,
    required String location,
    required String teacher,
    required String courseCode,
    required String credit,
    required int dayIndex,
    required int startSection,
    required int sectionCount,
    required int colorIndex,
    required List<int> weeks,
    String note = '',
    Map<int, String> weekNotes = const {},
  }) {
    return _CourseSeed(
      title: title,
      location: location,
      teacher: teacher,
      courseCode: courseCode,
      credit: credit,
      dayIndex: dayIndex,
      startSection: startSection,
      sectionCount: sectionCount,
      colorIndex: colorIndex,
      weeks: weeks,
      note: note,
      weekNotes: weekNotes,
    );
  }

  static ScoreEntry _score(
    String semester,
    String code,
    String name,
    String score,
    String credit,
    String assessment,
    String attribute,
    String teacher,
  ) {
    return ScoreEntry(
      semester: semester,
      courseCode: code,
      courseName: name,
      score: score,
      scoreFlag: '正常',
      credit: credit,
      totalHours: '${(double.tryParse(credit) ?? 1) * 16}',
      assessmentMethod: assessment,
      courseAttribute: attribute,
      courseNature: '专业教育',
      teacher: teacher,
    );
  }

  static String _previousSemester(String term, DateTime date) {
    final parts = term.split('-');
    if (parts.length == 3) {
      final first = int.tryParse(parts[0]);
      final last = int.tryParse(parts[1]);
      if (first != null && last != null && parts[2] == '1') {
        return '${first - 1}-$last-2';
      }
    }
    return '${date.year - 1}-${date.year}-2';
  }

  static String _date(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)}';
  }

  static String _timestamp(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${_date(value)} ${two(value.hour)}:${two(value.minute)}:00';
  }
}

class _CourseSeed {
  const _CourseSeed({
    required this.title,
    required this.location,
    required this.teacher,
    required this.courseCode,
    required this.credit,
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.colorIndex,
    required this.weeks,
    required this.note,
    required this.weekNotes,
  });

  final String title;
  final String location;
  final String teacher;
  final String courseCode;
  final String credit;
  final int dayIndex;
  final int startSection;
  final int sectionCount;
  final int colorIndex;
  final List<int> weeks;
  final String note;
  final Map<int, String> weekNotes;
}
