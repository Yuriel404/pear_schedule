/// 可信资源：本应用使用的、由南京理工大学或梨课程管理并维护的网络资源。
///
/// 「关于 → 可信资源」页的唯一数据来源。新增外部服务时同步在这里登记；
/// 只登记属于学校（`*.njust.edu.cn`、`202.119.0.0/16`）或梨课程
/// （`njust.store`）的地址，其它第三方服务不要写入。
class TrustedResourceEntry {
  const TrustedResourceEntry({required this.host, required this.description});

  /// 主机名或 IP 地址（含端口）；`*.` 开头表示该域名及其全部子域名。
  final String host;

  /// 该资源在应用中的用途。
  final String description;
}

class TrustedResourceGroup {
  const TrustedResourceGroup({
    required this.title,
    required this.summary,
    required this.entries,
  });

  /// 分组标题（维护方）。
  final String title;

  /// 标题下的一行说明。
  final String summary;

  final List<TrustedResourceEntry> entries;
}

const String trustedResourceIntro = '可信资源是指本应用使用的、由南京理工大学或梨课程管理并维护的网络资源。';

const List<TrustedResourceGroup> trustedResourceGroups = [
  TrustedResourceGroup(
    title: '南京理工大学',
    summary: '学校域名及校内 IP 地址，由南京理工大学管理并维护。',
    entries: [
      TrustedResourceEntry(
        host: '*.njust.edu.cn',
        description:
            '南京理工大学及其子域名：教务系统、统一身份认证、智慧理工门户、'
            '研究生系统、实验教学、图书馆、一卡通、校园网等校级服务，'
            '以及 WebVPN 与常用链接中的校内站点。',
      ),
      TrustedResourceEntry(
        host: '202.119.81.112:8080',
        description: '课程总库（教学大纲官方数据源）',
      ),
      TrustedResourceEntry(host: '202.119.83.8', description: '论文管理系统'),
      TrustedResourceEntry(
        host: '202.119.83.14:8080',
        description: '图书馆 OPAC（馆藏检索）',
      ),
      TrustedResourceEntry(host: '202.119.83.29', description: '图书馆研讨室预约'),
      TrustedResourceEntry(
        host: '202.119.83.31:8080',
        description: '馆藏数字化借阅服务平台',
      ),
      TrustedResourceEntry(
        host: '202.119.85.137:8080',
        description: '国防特色通识教育平台',
      ),
      TrustedResourceEntry(
        host: '202.119.85.152:82',
        description: '大学生创新创业计划管理系统',
      ),
    ],
  ),
  TrustedResourceGroup(
    title: '梨课程',
    summary: '梨课程域名及其子域名，由梨课程管理并维护。',
    entries: [
      TrustedResourceEntry(host: 'njust.store', description: '梨课程主域名'),
      TrustedResourceEntry(
        host: 'course-cdn.njust.store',
        description:
            '远端内容分发：更新信息、公告、校历、安装包、常用链接、'
            '感谢名单、功能开关与校园图片',
      ),
      TrustedResourceEntry(host: 'course.njust.store', description: '梨课程网页版'),
      TrustedResourceEntry(
        host: 'm.njust.store',
        description: '梨课程官网：用户协议、隐私政策与反馈入口',
      ),
      TrustedResourceEntry(
        host: 'auth2.njust.store',
        description: '梨课程账号中心（登录与账号管理）',
      ),
      TrustedResourceEntry(host: 'verify.njust.store', description: '学籍认证服务'),
      TrustedResourceEntry(
        host: 'kcdg.njust.store',
        description: '课程大纲镜像与课程总库',
      ),
      TrustedResourceEntry(host: 'enhance.njust.store', description: '选修课分类表'),
      TrustedResourceEntry(
        host: 'proxy-service.njust.store',
        description: '网页版请求代理（访问校内资源时转发请求）',
      ),
    ],
  ),
];
