/// 后台同步任务的稳定名称。
///
/// 这个名字会被写进系统的任务表里，**上线后不要再改**：改了等于注册一个
/// 新任务，旧任务会永远留在系统里（除非 App 被卸载）。
const String backgroundSyncTaskName = 'njust_background_sync';

/// 周期任务的执行间隔。
///
/// 同一个任务同时承担考试 / 成绩检查与电费刷新；电费刷新在任务内部按
/// 每天两个时段自行节流，不受 15 分钟频率影响。
///
/// 15 分钟是 Android WorkManager 的**硬下限**（比它更小会被系统自动抬到
/// 15 分钟），而且它只表示"最快 15 分钟一次"——实际执行时机由系统根据电量、
/// 网络、后台限制等决定，可能几小时才跑一次。这里不做任何"精确时间轮询"
/// 的假设，也不通过高频 Timer 或前台 Service 去逼近它。
const Duration backgroundSyncInterval = Duration(minutes: 15);
