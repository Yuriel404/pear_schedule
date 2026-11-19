# SharedPreferences 单元素列表故障分析

> 现象：`PlatformException(RuntimeException, java.lang.ClassNotFoundException: java.util.Collections$SingletonList)`
> 影响版本：**v1.2.0 / v1.2.1**（`ab1f3d9`，2026-11-15「重构课程表小组件状态与课程提醒」引入）
> 状态：**已修复**（2026-11-18，见 [第 10 节实施记录](#10-实施记录2026-11-18)），待发版验证

---

## 0. 摘要

| 项 | 内容 |
|---|---|
| 报障表现 | 部分用户设置读不出来；日志里出现上述 `PlatformException` |
| 根因一句话 | **原生小组件代码往 Flutter 的 prefs 命名空间写了一个单元素 `StringSet`；`shared_preferences_android` 的兼容迁移路径把它转成 `Collections$SingletonList` 写回磁盘，而它自己的白名单拒收这个类型** |
| 触发条件 | 提醒去重集合恰好为 1 个元素，且跨过两次 `getAll()` |
| 是否崩溃 | 不是进程崩溃，是 Dart 侧 `SharedPreferences.getInstance()` 整体失败 |
| 与设备无关 | 任何 ROM / 任何 Android 版本都会中，纯数据相关 |
| 自愈条件 | 集合长到 ≥2 个元素，或用户关闭课程提醒（走 `remove`） |

---

## 1. 报障现场

```
PlatformException(RuntimeException
  java.lang.RuntimeException: java.lang.ClassNotFoundException:
  java.util.Collections$SingletonList, Cause: java.lang.ClassNotFoundException:
  java.util.Collections$SingletonList, Stacktrace: java.lang.RuntimeException: ...
    at gx0.I(r8-map-id-d2ae0844...:3)
    at ju.j(...:88)
    at wdO.b(...:109)
    at s51.k(...:39)
    at p1.v(...:24)
    at gk.run(...:62)
    at q4.run(...:586)
    at java.util.concurrent.ThreadPoolExecutor.runWorker(...)
```

三个特征决定了排查方向：

1. `PlatformException` —— 异常不是原生崩溃，而是跨 MethodChannel 回传到 Dart 的；
2. `code = "RuntimeException"` 且 `message` 里带 `Cause:` / `Stacktrace:` —— 这是 **Pigeon 生成代码**的 `wrapError()` 格式；
3. 栈尾是 `ThreadPoolExecutor` —— 调用跑在 Pigeon 的**后台任务队列**上。

---

## 2. 先排除的四个假设

| 假设 | 结论 | 依据 |
|---|---|---|
| R8 裁剪/混淆把类删了 | **否** | 缺的是 `java.*` 平台类，R8 既不改名也不裁剪；而且这个异常是插件**主动 throw** 的 |
| Microsoft Clarity 的问题 | **否** | Pigeon 的 `"Cause: " + cause + ", Stacktrace: "` 是**生成器模板**，本项目 6 个插件（clarity / image_picker / shared_preferences / url_launcher / video_player / workmanager）都有一模一样的代码，格式无区分度 |
| 设备/ROM 缺这个类 | **否** | `Collections.singletonList()` 在所有 Android 版本上都返回这个类；异常在加载前就被白名单抛出 |
| 本地数据损坏/类名乱码 | **否** | 类名来自 Java 序列化流里的 class descriptor，不是硬编码字符串（dex 里也没有这个字面量） |

> 排查教训：`PlatformException` 的错误文案**不能**用来判断归属插件，必须回到"哪个库会主动抛这个异常类型"。

---

## 3. 根因链（5 步，全部有源码依据）

### 3.1 原生代码往 Flutter 的 prefs 命名空间写了一个 `StringSet`

`android/app/src/main/kotlin/com/njustschedule/njust_schedule/widget/CourseNotificationManager.kt`

```kotlin
object CourseNotificationManager {
    private const val PREFS_NAME = "FlutterSharedPreferences"              // :25  与 Flutter 共用同一个文件
    private const val FIRED_KEYS_KEY = "flutter.course_reminder_fired_keys" // :27  还带 flutter. 前缀
    ...
    val updated = fired.toMutableSet()
    updated.add(desired.dedupKey)
    desired.suppressPreClassKey?.let(updated::add)
    val bounded = if (updated.size > 120) updated.toList().takeLast(80).toSet() else updated
    prefs(context).edit().putStringSet(FIRED_KEYS_KEY, bounded).apply()     // :81
```

**同时满足了三个"致命"条件**：同一个 prefs 文件、`flutter.` 前缀（会被插件扫到）、类型是 `Set`。
`bounded` 是"已发过的提醒去重键"，**一门课第一次提醒时只有 1 个元素**。

### 3.2 插件读到 `Set`，走兼容迁移，`toList()` 产出 `SingletonList`

`shared_preferences_android-2.4.28`，`LegacySharedPreferencesPlugin.kt`

```kotlin
} else if (value is Set<*>) {
  // This only happens for previous usage of setStringSet. The app expects a list.
  @Suppress("UNCHECKED_CAST") val listValue = (value as Set<String>).toList()   // ← 关键
  preferences.edit()
      .remove(key)
      .putString(key, LIST_PREFIX + listEncoder.encode(listValue))              // :147
      .apply()
  return listValue
}
```

Kotlin stdlib 的 `Iterable.toList()` 行为：size==0 → `emptyList()`；**size==1 → `listOf(元素)`，即 `Collections.singletonList`**；否则 `ArrayList`。

于是插件用 `ObjectOutputStream` 把 `Collections$SingletonList` 序列化后 base64 写回同一个 key。
**这一次调用不炸**（它直接 `return listValue` 给 Dart）——故障被推迟到下一次。

### 3.3 落盘格式

```kotlin
const val LIST_PREFIX = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu"        // SharedPreferencesPlugin.kt:35
const val JSON_LIST_PREFIX = "$LIST_PREFIX!"                              // :37 新版本已改用 JSON
```

磁盘上：`flutter.course_reminder_fired_keys = LIST_PREFIX + base64(Java 序列化字节)`。

### 3.4 下次读取时，被插件自己的白名单拒绝

`StringListObjectInputStream.kt`（全文 20 行）

```kotlin
class StringListObjectInputStream(input: InputStream) : ObjectInputStream(input) {
  override fun resolveClass(desc: ObjectStreamClass?): Class<*>? {
    val allowList = setOf(
        "java.util.Arrays$ArrayList",
        "java.util.ArrayList",
        "java.lang.String",
        "[Ljava.lang.String;")
    val name = desc?.name
    if (name != null && !allowList.contains(name)) {
      throw ClassNotFoundException(desc.name)   // ← 就是这一行
    }
    return super.resolveClass(desc)
  }
}
```

这个白名单是安全加固（防"注入 prefs 触发任意反序列化"），由 flutter/packages PR **#8187** 于 2024-12 引入。
它只考虑了 `ArrayList` / `Arrays$ArrayList`，**没考虑插件自己的迁移路径会产出 `SingletonList`**——自己写的值自己读不了。

### 3.5 包装成 `PlatformException` 的完整链路

```kotlin
// LegacySharedPreferencesPlugin.kt ListEncoder.decode
try {
  val stream = StringListObjectInputStream(ByteArrayInputStream(Base64.decode(listString, 0)))
  return stream.readObject() as List<String>
} catch (e: IOException) { throw RuntimeException(e) }
  catch (e: ClassNotFoundException) { throw RuntimeException(e) }   // :176

// Messages.g.kt（Pigeon 生成）
fun wrapError(exception: Throwable): List<Any?> = listOf(
  exception.javaClass.simpleName,                                    // :26  → code = "RuntimeException"
  exception.toString(),                                              //      → message
  "Cause: " + exception.cause + ", Stacktrace: " + Log.getStackTraceString(exception))  // :33 → details
```

调用入口在 `Messages.g.kt:99` 的 `binaryMessenger.makeBackgroundTaskQueue()`——这就是日志里 `q4.run → gk.run → ThreadPoolExecutor` 的来源。

### 时序

```
启动 N    原生 refresh() → putStringSet(1 个元素)
          Dart getInstance() → getAll → 命中 Set 分支 → 迁移写 blob（不炸，返回 List）
启动 N+1  Dart getInstance() → getAll → transformPref → decode → CNFE → PlatformException
```

---

## 4. 为什么只影响"个别用户"

| 用户状态 | 结果 |
|---|---|
| 去重集合停在 **1 个元素**，且跨过两次 `getAll()` | **持续故障**（报障的这批人：轻度用户，只收到过一条课程提醒就退出） |
| 集合长到 ≥2（第二门课提醒 / 同课不同节次） | 下次迁移成 `ArrayList` → 在白名单内 → **自愈** |
| 用户关闭课程提醒 | `!isEnabled` 分支执行 `remove(FIRED_KEYS_KEY)` → **自愈** |
| 从没触发过提醒 | 完全无感 |

---

## 5. 连带故障（比报障更严重）

1. **Dart 侧整体失效**：`getAll()` 抛异常意味着 `SharedPreferences.getInstance()` 失败，**不是某一个 key 读不到，而是整个设置层不可用**——语言/主题/课表配置全部回默认，且用户无从自救。
2. **原生侧 `ClassCastException`（历史风险，现已兜底）**：迁移后该 key 变成 String 时，
   `CourseNotificationManager.firedKeys()` 的 `getStringSet` 会抛 CCE（Android 的
   `SharedPreferencesImpl.getStringSet` 是非检查转换），让整条通知刷新链路在广播里崩掉。
   该方法现已用 try/catch 捕获并删除脏键（最坏代价只是重复提醒一次），本节保留背景说明。

---

## 6. 复现方法

### 6.1 自动化复现（推荐，不依赖设备）

`android/app/src/test/kotlin/com/njustschedule/njust_schedule/storage/SingletonListPoisoningTest.kt`

```bash
cd android
./gradlew :app:testDebugUnitTest --tests "*SingletonListPoisoningTest*" --offline
```

实测结果（2026-11-18）：

```
tests="3" skipped="0" failures="0" errors="0"
  ✓ kotlin toList on single element set returns SingletonList
  ✓ plugin decoder rejects the value produced by its own migration
  ✓ two element list survives the same round trip
```

这个测试把两个前提都钉死了：
- `setOf(单元素).toList().javaClass.name == "java.util.Collections$SingletonList"`（故障起点）
- 用**插件自己的** `StringListObjectInputStream` 反序列化这个值 → `ClassNotFoundException("java.util.Collections$SingletonList")`
- 对照组：2 元素列表正常往返

### 6.2 真机端到端（复刻真实时序）

1. 装 v1.2.0 / v1.2.1 包，打开 App，设置里开启「课程提醒」；
2. 让 `CourseNotificationManager.refresh()` 发一条提醒（进课前 25 分钟窗口，或等小组件刷新），
   此时 `flutter.course_reminder_fired_keys` 变成**单元素 StringSet**；
3. **杀掉进程，重新打开**（第 1 次 `getAll`：迁移，不报错）；
4. **再杀掉进程，再打开**（第 2 次 `getAll`：抛 CNFE）。

验证：

```bash
adb shell run-as com.njustschedule.njust_schedule \
  cat shared_prefs/FlutterSharedPreferences.xml | grep course_reminder_fired_keys
```

看到值是 `VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu` 开头就说明已经中毒。

### 6.3 注入毒数据（最快，跳掉等待提醒的步骤）

把下面这串**原样**写入 `shared_prefs/FlutterSharedPreferences.xml` 的
`flutter.course_reminder_fired_keys` 节点，然后重启 App 即必然复现：

```
VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3QurO0ABXNyACNqYXZhLnV0aWwuQ29sbGVjdGlvbnMkU2luZ2xldG9uTGlzdCrvKRA8p5uXAgABTAAHZWxlbWVudHQAEkxqYXZhL2xhbmcvT2JqZWN0O3hwdAAcY291cnNlX3JlbWluZGVyOjIwMjYtMTEtMTg6MQ==
```

（中间那段 base64 解码后含明文 `java.util.Collections$SingletonList`。生成方式：JDK 17 里
`new ObjectOutputStream(...).writeObject(Collections.singletonList("x"))` 再 Base64。）

需要写文件时用 **debug 包**（debuggable，`run-as` 有权限；本项目 debug 也用发布签名，可直接覆盖安装）：

```bash
adb shell run-as com.njustschedule.njust_schedule \
  sh -c 'cat > shared_prefs/FlutterSharedPreferences.xml' < local.xml
# 或者用 adb pull / push 配合 run-as 复制
```

### 6.4 从故障机取证

```bash
adb shell run-as <pkg> cat shared_prefs/FlutterSharedPreferences.xml
# 取 flutter.course_reminder_fired_keys 的值，去掉 LIST_PREFIX 前缀后：
echo '<base64>' | base64 -d | strings | grep -i singleton
```

能解出 `java.util.Collections$SingletonList` 即为确诊，无需依赖崩溃平台。

---

## 7. 修复方案

### P0-1 解毒（必须先上线，且必须早于 Dart 首次 `getInstance()`）

已经中毒的用户，Dart 侧连 `SharedPreferences.getInstance()` 都拿不到，**没法自救**，必须原生清理：

```kotlin
// NjustScheduleApplication.onCreate() 里（Manifest 的 android:name 指向它）
// 必须在任何 Dart 代码之前同步清理，覆盖无界面的后台进程
LegacyPrefsSanitizer.sanitize(this)
// LegacyPrefsSanitizer 内部：remove("flutter.course_reminder_fired_keys").commit()
```

启动入口统一在 `NjustScheduleApplication.onCreate()`（`LegacyPrefsSanitizer.sanitize`），覆盖无界面的后台进程，不必在各小组件入口重复清理。代价：该用户可能重复收到一次提醒（去重记录丢了），可以接受。

### P0-2 治本：原生不要再往 `flutter.` 命名空间写 `Set`

```kotlin
// Before
private const val FIRED_KEYS_KEY = "flutter.course_reminder_fired_keys"
// After：搬到自己的命名空间，插件只扫 flutter. 前缀，从此 putStringSet 完全安全
private const val FIRED_KEYS_KEY = "njust.course_reminder_fired_keys"
```

已中毒的 `flutter.course_reminder_fired_keys` 由 P0-1 清掉；老 key 里没有需要保留的数据。

### P1 Dart 侧兜底

`SharedPreferences.getInstance()` 包一层 try/catch，失败时降级到内存默认值并上报。
否则以后任何 SDK 再往 prefs 里写坏数据，都会造成"整层设置不可用"这种大范围故障。

### P2 上游（建议提，影响面是全 Flutter 生态）

问题本质：**插件的兼容迁移路径会产出它自己白名单拒收的类型**。
正确修法是把迁移分支改成 `ArrayList(...)`：

```kotlin
val listValue = ArrayList((value as Set<String>).toList())
```

可以直接用下面这段提 issue（flutter/flutter，标签 `p: shared_preferences` / `platform-android`）：

> When shared_preferences_android migrates a legacy `Set` preference (see
> `LegacySharedPreferencesPlugin.transformPref`), it calls `(value as Set<String>).toList()`.
> For a single-element set Kotlin returns `Collections.singletonList(...)`, which is then
> Java-serialized and stored. On the next read, `StringListObjectInputStream.resolveClass`
> rejects it because `java.util.Collections$SingletonList` is not in the allow list
> (added in #8187), throwing `ClassNotFoundException` and permanently breaking
> `SharedPreferences.getInstance()` for that install. Fix: use `ArrayList(...)` in the
> migration branch, and/or add `java.util.Collections$SingletonList` to the allow list.

---

## 8. 检查清单（避免再犯）

- [ ] **不要**往 `FlutterSharedPreferences` 里写 `flutter.` 前缀的非原始类型（`StringSet` 尤其危险）；
- [ ] 原生与 Flutter 共享 prefs 时，key 一律用自己的命名空间前缀；
- [ ] `shared_preferences` 的"Java 序列化 + Base64"是历史包袱，读写格式都不可依赖，需要存列表优先用 JSON 字符串；
- [ ] 升级 `shared_preferences_android` 时留意兼容迁移分支（历史上 #8187、#8512 都是这一类问题）；
- [ ] 所有 `SharedPreferences.getInstance()` 调用点应有兜底，避免单点故障放大成全局故障。

---

## 9. 附录：排查用到的关键命令

```bash
# 1. 确认构建跑过 R8、Clarity 是否被混淆（mapping 反查）
grep -E "^com\.microsoft\.clarity\.[^ ]+ -> " build/app/outputs/mapping/release/mapping.txt | head

# 2. 比对 APK 的 r8-map-id（dex 被压缩过，必须解压再搜）
unzip -p app-release.apk "classes*.dex" | grep -a -o "r8-map-id-[0-9a-f]\{32\}" | sort -u

# 3. 确认故障包与本地 mapping 是否同一份（本次结论：不是，所以本地无法 retrace）

# 4. 自动化复现
cd android && ./gradlew :app:testDebugUnitTest --tests "*SingletonListPoisoningTest*" --offline
```

> 环境备忘：pub 缓存不在 `~/.pub-cache`，而在 `D:/Pub/Cache`；
> `build/app/outputs/mapping/release/mapping.txt` 每次构建都会被覆盖，**必须按 map-id 归档**，否则线上崩溃无法 retrace。

---

## 10. 实施记录（2026-11-18）

### 10.1 改动清单

| # | 文件 | 改动 | 作用 |
|---|---|---|---|
| 1 | `android/app/src/main/kotlin/.../LegacyPrefsSanitizer.kt`（新增） | 启动时 `remove("flutter.course_reminder_fired_keys")`，`commit()` 同步落盘 | **解毒**：清掉 1.2.0/1.2.1 留下的毒 blob |
| 2 | `android/app/src/main/kotlin/.../NjustScheduleApplication.kt`（新增） | `Application.onCreate()` 里调用上面的清理 | 保证清理**早于任何 Dart 代码**，覆盖无界面的后台同步进程 |
| 3 | `android/app/src/main/AndroidManifest.xml` | `android:name` 由 `${applicationName}` 改为 `.NjustScheduleApplication` | 注册自定义 Application |
| 4 | `.../widget/CourseNotificationManager.kt` | 去重键 `flutter.course_reminder_fired_keys` → `njust.course_reminder_fired_keys`；`firedKeys()` 增加 `ClassCastException` 兜底 | **治本**：离开插件命名空间，插件不再扫描该键；同时防御"键被写成非 Set"的情况 |
| 5 | `lib/services/preferences_service.dart` | `open()` 失败时降级为内存态（读取返回 null、写入返回 false） | **兜底**：未来再出现同类脏数据，不会把"读不到设置"放大成"应用不可用" |
| 6 | `android/app/src/test/kotlin/.../SingletonListPoisoningTest.kt`（新增） | 3 个用例 | 复现与回归 |

### 10.2 上线注意

- **1、2、3 必须一起发**：只改 key（#4）不删旧键，已经中毒的用户升级后仍然起不来。
- 清理代码建议保留**至少两个版本**：长期不升级的用户从 1.2.0 直接跳到 1.2.4 时仍能被清理。
- 用户侧影响：升级后**第一次启动**即清掉毒数据；去重记录丢失，最坏情况是**重复收到一次课程提醒**。
- 旧键删除后会回到"没有发过提醒"的状态，提醒会在下一个课前窗口重新发出。

### 10.3 验证结果

| 验证项 | 结果 |
|---|---|
| `./gradlew :app:processDebugManifest :app:compileDebugKotlin --offline` | BUILD SUCCESSFUL |
| 合并后的 manifest 是否注册新 Application | ✅ `android:name="com.njustschedule.njust_schedule.NjustScheduleApplication"` |
| `flutter analyze lib/services/preferences_service.dart` | No issues found |
| `./gradlew :app:testDebugUnitTest --tests "*SingletonListPoisoningTest*"` | 3/3 通过 |
| `flutter test`（全量） | **1205/1205 通过** |

### 10.4 未做 / 后续

- **版本号未改**（仍为 `1.2.1+10120`），发修复版前需要 bump 并补 `RELEASE_NOTES.md`。
- 另有 3 个文件、5 处**直接**调用 `SharedPreferences.getInstance()` 的地方未走降级：`lib/services/backup_service.dart:89,142`、`lib/services/peer_schedule_service.dart:12`、`lib/views/webvpn_page.dart:52,70`。它们失败只影响各自功能，不会拖垮全局，暂不扩大改动面。
- 上游 issue 尚未提交（文案见第 7 节 P2），建议同步提给 flutter/packages，避免其它 App 踩同一个坑。
