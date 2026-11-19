import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/study_room.dart';
import '../services/study_room_service.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/list_skeleton.dart';
import 'study_room_book_page.dart';
import 'study_room_orders_page.dart';

/// 南京研讨室（图书馆研修小间）预约。
///
/// 账号沿用本地已登录的校园卡号，密码是研讨室系统**独立**的（初始为空）。
/// 接口与业务规则见 `docs/图书馆研讨室预约设计.md`。
class StudyRoomPage extends StatefulWidget {
  const StudyRoomPage({super.key});

  @override
  State<StudyRoomPage> createState() => _StudyRoomPageState();
}

class _StudyRoomPageState extends State<StudyRoomPage> {
  /// 首次访问时用 AppScope 里的依赖装配：研讨室要拿落盘的教务会话 Cookie
  /// 去静默换 WebVPN 门票（见 StudyRoomService._ensureWebVpnTicket）。
  late final StudyRoomService _service = StudyRoomService(
    sessionPersistence: AppScope.of(context).sessionPersistence,
    onStage: (stage) {
      if (!mounted || _stage == stage) return;
      setState(() => _stage = stage);
    },
  );

  int _day = 0;
  bool _booting = true;
  bool _loadingDay = false;
  bool _started = false;
  String? _fatalError;
  String _fatalDetail = '';

  /// 启动走到哪一步。换 WebVPN 门票、登录、拉房态都是独立往返，光转圈用户
  /// 不知道在等什么，这里跟着 service 上报的进度换文案。
  StudyRoomStage? _stage;

  /// 当前错误是不是「登录/凭据」类失败。只有这类才值得提供“重新输入密码”。
  bool _loginFailed = false;
  List<RoomDayState> _states = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // 依赖必须在这里取（initState 里拿不到 InheritedWidget），但**弹窗不能在
    // 这一帧推**：didChangeDependencies 处于 build 阶段，此时 showDialog 会让
    // 路由在构建过程中入栈，弹窗虽然显示出来，按钮却点不动、也关不掉。
    // 交给首帧结束后的回调，界面先出 loading，再弹密码框。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_bootstrap());
    });
  }

  Future<void> _bootstrap() async {
    if (!mounted) return;
    final dependencies = AppScope.of(context);
    final username = dependencies.account.savedUsername?.trim() ?? '';
    if (username.isEmpty) {
      setState(() {
        _booting = false;
        _fatalError = '请先登录教务系统';
        _fatalDetail = '研讨室沿用校园卡号，未登录时无法确定用哪个账号预约。';
        _loginFailed = false;
      });
      return;
    }

    var password = dependencies.settings.studyRoomPassword;
    if (password == null) {
      final input = await _askPassword(username);
      if (input == null) {
        if (mounted) Navigator.of(context).maybePop();
        return;
      }
      password = input;
      await dependencies.settings.setStudyRoomPassword(input);
    }

    try {
      await _service.login(username: username, password: password);
      if (mounted) _loginFailed = false;
      await _loadDay(_day);
      if (password.isEmpty && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('登录成功。当前仍是初始空密码，建议尽快在图书馆网站修改'),
              duration: Duration(seconds: 5),
            ),
          );
      }
    } on StudyRoomException catch (error) {
      if (!mounted) return;
      setState(() {
        _fatalError = '登录研讨室失败';
        _fatalDetail = error.message;
        _loginFailed = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _fatalError = '登录研讨室失败';
        _fatalDetail = '$error';
        _loginFailed = true;
      });
    } finally {
      if (mounted) setState(() => _booting = false);
    }
  }

  /// 原样重试：不动已保存的密码，适合网络/会话类失败。
  void _retryLogin() {
    setState(() {
      _booting = true;
      _stage = null;
      _fatalError = null;
      _loginFailed = false;
    });
    unawaited(_bootstrap());
  }

  /// 清掉已保存的研讨室密码并重新询问。
  ///
  /// 研讨室系统对**任何凭据失败只回一句「请输入用户名！」**（空账号、账号不存在、
  /// 密码错误都是这句），而密码在 App 里只在这一页首次进入时录入过一次、
  /// 存下后一直复用。没有这条出口时，用户第一次填错（拿教务密码来试是最常见的
  /// 情形）就会被永久锁在门口，重装才能恢复——所以必须给。
  ///
  /// 这里**先弹框、拿到输入再清旧值**：中途取消要能原样退回错误页，
  /// 不能把已存的密码先删掉。
  Future<void> _reenterPassword() async {
    final dependencies = AppScope.of(context);
    final username = dependencies.account.savedUsername?.trim() ?? '';
    if (username.isEmpty) return;
    final input = await _askPassword(username);
    if (input == null || !mounted) return;
    await dependencies.settings.setStudyRoomPassword(input);
    if (!mounted) return;
    setState(() {
      _booting = true;
      _stage = null;
      _fatalError = null;
      _fatalDetail = '';
      _loginFailed = false;
    });
    await _bootstrap();
  }

  /// 返回 null 表示取消；返回空串表示用户确认密码为空（合法状态）。
  Future<String?> _askPassword(String username) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('登录研讨室系统'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '账号：$username（沿用本地登录的校园卡号）',
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 10),
            Text(
              '密码与教务不同，初始为空',
              style: TextStyle(
                fontSize: 12,
                height: 1.55,
                color: AppColors.textSecondary(dialogContext),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '研讨室密码（可为空）',
                hintText: '留空即用初始密码登录',
                isDense: true,
              ),
              onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('登录'),
          ),
        ],
      ),
    );
    // 路由弹出后退出动画还在跑，TextField 仍会重建；这时立刻 dispose 控制器会
    // 抛「A TextEditingController was used after being disposed」。等动画
    // （DialogRoute 默认 150ms）跑完再释放。
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 300),
        controller.dispose,
      ),
    );
    return result;
  }

  Future<void> _loadDay(int day) async {
    if (mounted) {
      setState(() {
        _loadingDay = true;
        _fatalError = null;
      });
    }
    try {
      final states = await _service.loadDay(day);
      if (!mounted) return;
      setState(() => _states = states);
    } on StudyRoomException catch (error) {
      if (!mounted) return;
      setState(() {
        _fatalError = '读取房态失败';
        _fatalDetail = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _fatalError = '读取房态失败';
        _fatalDetail = '$error';
      });
    } finally {
      if (mounted) setState(() => _loadingDay = false);
    }
  }

  Future<void> _openBook(RoomDayState state) async {
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => StudyRoomBookPage(
          service: _service,
          availability: state,
          day: _day,
        ),
      ),
    );
    if (submitted == true && mounted) {
      unawaited(_loadDay(_day));
    }
  }

  Future<void> _openOrders() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => StudyRoomOrdersPage(service: _service),
      ),
    );
    if (changed == true && mounted) {
      unawaited(_loadDay(_day));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('南京研讨室预约'),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: '修改密码',
            onPressed: _booting ? null : _reenterPassword,
            icon: const Icon(Icons.vpn_key_outlined),
          ),
          IconButton(
            tooltip: '我的预约',
            onPressed: _booting || _fatalError != null ? null : _openOrders,
            icon: const Icon(Icons.event_note_outlined),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_booting) return _buildBootBody(context);
    if (_fatalError != null) {
      return _ErrorView(
        title: _fatalError!,
        detail: _fatalDetail,
        onRetry: _retryLogin,
        // 凭据类失败时，“重试”只会重复同一个错密码，必须给一条换密码的路。
        changePasswordLabel: _loginFailed ? '修改密码' : null,
        onChangePassword: _loginFailed ? _reenterPassword : null,
      );
    }
    return RefreshIndicator(
      onRefresh: () => _loadDay(_day),
      child: ListView(
        padding: EdgeInsets.fromLTRB(14, 4, 14, 16 + bottomSafePadding(context)),
        children: [
          _buildDayStrip(context),
          const SizedBox(height: 10),
          if (_loadingDay)
            _LoadingHint(stage: _stage, compact: true)
          else ...[
            for (final state in _states) ...[
              _RoomCard(state: state, onTap: () => _openBook(state)),
              const SizedBox(height: 10),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                '房间至少 3 人使用，需填写用途；预约后须在开始前 10 分钟至后 30 分钟内刷卡进入。',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.55,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 首屏：状态文案 + 骨架。
  ///
  /// 两样一起给不是重复——文案说明卡在哪一步（换票 / 登录 / 拉房态），
  /// 骨架说明「这一页长什么样、马上就填满」，等十几秒时比单放转圈或单放
  /// 灰块都更好受。骨架和真卡片同形状，数据到达后不会整页跳一下。
  Widget _buildBootBody(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(14, 18, 14, 16 + bottomSafePadding(context)),
      children: [
        _LoadingHint(stage: _stage),
        const SizedBox(height: 18),
        const StudyRoomSkeleton(),
      ],
    );
  }

  Widget _buildDayStrip(BuildContext context) {
    final labels = <String>['今天', '明天'];
    final now = DateTime.now();
    final weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    for (var offset = 2; offset < 7; offset++) {
      final date = now.add(Duration(days: offset));
      labels.add('周${weekdays[date.weekday - 1]}');
    }
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: labels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final selected = index == _day;
          return GestureDetector(
            onTap: () {
              if (_day == index) return;
              setState(() => _day = index);
              unawaited(_loadDay(index));
            },
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.accentDeep(context)
                    : AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(19),
              ),
              child: Text(
                labels[index],
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? Theme.of(context).colorScheme.onPrimary
                      : AppColors.textSecondary(context),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RoomCard extends StatefulWidget {
  const _RoomCard({required this.state, required this.onTap});

  final RoomDayState state;
  final VoidCallback onTap;

  @override
  State<_RoomCard> createState() => _RoomCardState();
}

class _RoomCardState extends State<_RoomCard> {
  /// 占用/空闲区间默认每类只列 2 段，超出的点「展开」再看全。
  bool _expanded = false;

  /// 色条两端的时间刻度：只标开放区间，避免 84 个点没有参照物。
  static TextStyle _axisStyle(BuildContext context) => TextStyle(
    fontSize: 9.5,
    color: AppColors.textSecondary(context).withValues(alpha: 0.75),
  );

  /// `09:00–10:40、14:00–15:00`；超出 [limit] 段时折叠成「… 等 N 段」。
  static String _ranges(List<String> labels, int limit) {
    if (labels.length <= limit) return labels.join('、');
    return '${labels.take(limit).join('、')} 等 ${labels.length} 段';
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final room = state.room;
    final bookable = room.bookable;
    final secondary = AppColors.textSecondary(context);
    final titleColor = bookable
        ? AppColors.textPrimary(context)
        : secondary.withValues(alpha: 0.6);
    // 占用和空闲都给出来：只列占用的话，用户还得自己算哪段能约。
    final busy = [for (final span in state.busySpans) span.label];
    final free = [for (final span in state.freeSpans) span.label];
    final limit = _expanded ? 9999 : 2;
    final collapsible = busy.length > 2 || free.length > 2;
    final detailStyle = TextStyle(fontSize: 11.5, height: 1.4, color: secondary);

    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: bookable ? widget.onTap : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      room.name.isEmpty ? '研讨室 ${room.id}' : room.name,
                      // 房间名带楼层/方位，窄屏一行放不下；截断会把区分房间的
                      // 关键信息吃掉，宁可让它折成两行。
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                        height: 1.25,
                      ),
                    ),
                  ),
                  Text(
                    '${room.minCount}-${room.maxCount} 人',
                    style: TextStyle(fontSize: 11.5, color: secondary),
                  ),
                  if (!bookable) ...[
                    const SizedBox(width: 8),
                    _Tag(
                      text: room.state == 1 ? '需现场登记' : '暂不可约',
                      color: secondary,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 9),
              _BusyBar(slots: state.slots, muted: !bookable),
              if (state.openAt.isNotEmpty || state.closeAt.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    children: [
                      Text(state.openAt, style: _axisStyle(context)),
                      const Spacer(),
                      Text(state.closeAt, style: _axisStyle(context)),
                    ],
                  ),
                ),
              const SizedBox(height: 7),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (busy.isEmpty)
                          Text(
                            state.openAt.isEmpty || state.closeAt.isEmpty
                                ? '全天空闲'
                                : '全天空闲（${state.openAt}–${state.closeAt}）',
                            style: detailStyle,
                          )
                        else ...[
                          Text(
                            '占用 ${_ranges(busy, limit)}',
                            maxLines: _expanded ? 6 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: detailStyle,
                          ),
                          if (free.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              '空闲 ${_ranges(free, limit)}',
                              maxLines: _expanded ? 6 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: detailStyle,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                  if (collapsible)
                    GestureDetector(
                      onTap: () => setState(() => _expanded = !_expanded),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.only(
                          left: 10,
                          top: 4,
                          bottom: 4,
                        ),
                        child: Text(
                          _expanded ? '收起' : '展开',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.accentDeep(context),
                          ),
                        ),
                      ),
                    )
                  else if (bookable)
                    Text(
                      '预约',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accentDeep(context),
                      ),
                    ),
                ],
              ),
              if (room.tip.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  room.tip,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: secondary.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 加载过程中的状态说明。
///
/// 研讨室的首次进入是「换 WebVPN 门票 → 登录 → 逐间拉房态」三段独立网络往返，
/// 校外往往要十几秒。只放一个转圈的话用户不知道是在卡住还是真的在跑，
/// 所以按 service 上报的 [StudyRoomStage] 换一行结论，再配一行说明为什么慢
/// （内网限制、密码与教务独立）。文字只解释原因，不让用户动手。
class _LoadingHint extends StatelessWidget {
  const _LoadingHint({this.stage, this.compact = false});

  final StudyRoomStage? stage;

  /// 换日/下拉刷新时用：竖直留白收窄，接在日期条下面。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (title, tip) = switch (stage) {
      StudyRoomStage.webVpnTicket => (
        '正在申请 WebVPN 票据…',
        '预约系统仅限内网访问，校外需先经 WebVPN 转发',
      ),
      StudyRoomStage.signIn => (
        '正在登录研讨室系统…',
        '研讨室密码与教务独立，不同于统一身份认证',
      ),
      StudyRoomStage.roomState => ('正在读取房态…', '房态要逐间拉取，首次进入会慢几秒'),
      null => ('正在连接研讨室…', '预约系统仅限内网访问，校外需先经 WebVPN 转发'),
    };
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 26 : 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: AppColors.accentDeep(context),
            ),
          ),
          SizedBox(height: compact ? 10 : 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              tip,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, height: 1.5, color: secondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// 一天的占用条：84 段按 10 分钟画成一条，比逐段放 widget 轻得多。
class _BusyBar extends StatelessWidget {
  const _BusyBar({required this.slots, this.muted = false});

  final List<RoomSlot> slots;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    if (slots.isEmpty) {
      return Container(
        height: 10,
        decoration: BoxDecoration(
          color: AppColors.cardSoft(context),
          borderRadius: BorderRadius.circular(5),
        ),
      );
    }
    return SizedBox(
      height: 10,
      child: CustomPaint(
        painter: _BusyBarPainter(
          slots: slots,
          freeColor: AppColors.cardSoft(context),
          busyColor: muted
              ? AppColors.textSecondary(context).withValues(alpha: 0.35)
              : AppColors.accentDeep(context).withValues(alpha: 0.55),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _BusyBarPainter extends CustomPainter {
  _BusyBarPainter({
    required this.slots,
    required this.freeColor,
    required this.busyColor,
  });

  final List<RoomSlot> slots;
  final Color freeColor;
  final Color busyColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final background = Paint()..color = freeColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      background,
    );
    final busy = Paint()..color = busyColor;
    final step = size.width / slots.length;
    for (var index = 0; index < slots.length; index++) {
      if (!slots[index].busy) continue;
      final left = index * step;
      canvas.drawRect(
        Rect.fromLTWH(left, 0, step + 0.5, size.height),
        busy,
      );
    }
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, radius));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BusyBarPainter oldDelegate) =>
      oldDelegate.slots != slots ||
      oldDelegate.freeColor != freeColor ||
      oldDelegate.busyColor != busyColor;
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.title,
    required this.detail,
    required this.onRetry,
    this.changePasswordLabel,
    this.onChangePassword,
  });

  final String title;
  final String detail;
  final VoidCallback onRetry;

  /// 仅在凭据类失败时给出；为 null 时不渲染第二个按钮。
  final String? changePasswordLabel;
  final VoidCallback? onChangePassword;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 42,
              color: AppColors.textSecondary(context),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(onPressed: onRetry, child: const Text('重试')),
            if (changePasswordLabel != null && onChangePassword != null) ...[
              const SizedBox(height: 4),
              TextButton(
                onPressed: onChangePassword,
                child: Text(changePasswordLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
