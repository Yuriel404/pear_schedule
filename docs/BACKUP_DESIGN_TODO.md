# 云端备份设计 TODO（速记码模式，未排期）

2026-09-28 定稿。目标：用户可把自定义设置（偏好、备注、自定义课程、本地
调整、开学日期决定）备份到云端，并在另一台设备上凭速记码恢复。

## 设计决策（结论）

**速记码模式：随机码 = 备份地址 + 唯一凭证。** 无 CAS、无用户系统、无
token、无加密——备份体不包含任何敏感凭据（密码 / Cookie 永不进入），
对持码者完全可见可写，这正是产品语义：「愿意给别人就给」。

曾被否决的路线（留档防反复）：
- CAS / WebView / ticket 鉴权：为「按学号存取 + 防互相覆盖」设计，
  随机码模式下问题不存在，全部不需要；
- 密码派生密钥 E2E：有改密耦合问题，且数据不敏感，不值；
- OSS 直传：写鉴权必须有后端签发，不如直接落在已有服务器上；
- 密码 / 会话 Cookie 上云：任何方案下都禁止。

## 速记码

- 生成：`Random.secure()` 32 字节 → Base32 去填充，按 5 字符分组展示
  （形如 `XXXXX-XXXXX-XXXXX-XXXXX-XXXXX`，≥128 bit 熵）。
- 码即控制权：持有者可读取与覆盖备份。设置页提供「重新生成速记码」，
  生成后旧码立即失效（服务器删除旧记录或换码重挂）。
- UI 文案必须明示：「任何人拿到速记码即可读取和覆盖你的备份」。

## 备份 JSON 契约（version 1）

```json
{
  "version": 1,
  "createdAt": "2026-09-28T12:00:00Z",
  "appVersion": "1.1.7",
  "settings": {
    "themeMode": "system",
    "floatingSnackBar": true,
    "showGridVerticalLines": true,
    "showGridHorizontalLines": true,
    "showSectionStartTime": true,
    "showSectionEndTime": true,
    "overlapOffsetEnabled": true,
    "showNowIndicator": true,
    "todayColumnTint": true,
    "progressFillStyle": "none",
    "todayColumnEdge": "on",
    "showNoteStar": true,
    "hideJiangyinInSchedule": false,
    "showBuildingHintInDetail": true,
    "scheduleBackgroundOpacity": 0.32
  },
  "semesterDates": {
    "decided": { "<term>": "2026-08-24" },
    "tracked": { "<term>": { "date": "2026-08-24", "source": "cloud" } }
  },
  "scheduleUserData": {
    "<学号>": {
      "notes": { "<courseId>": { "note": "...", "weekNotes": {} } },
      "customCourses": [ /* CourseBlockData 序列化 */ ],
      "adjustments": [ /* 课程本地调整 */ ],
      "overrides": [ /* 整体编辑覆盖 */ ]
    }
  },
  "backgroundImage": null
}
```

- `settings` 字段与 `SettingsRepository` 的键一一对应（新增设置项时在此
  追加，`version` 递增由恢复端做兼容）。
- `semesterDates` 备份学生的开学日期决定与 tracked 来源（恢复后不再被
  云端重复询问）。
- `scheduleUserData` 按学号分档全量带走，恢复时整档回落到对应学号。
- `backgroundImage`：背景图压缩到 ≤200KB 后以 data URI 放入；超限则不
  备份并在 UI 提示。体积上限：整体 512 KB。
- 永不包含：密码、会话 Cookie、考试 / 成绩缓存、图片缓存。

## 服务器接口（并入 subprojects/go_proxy 或 proxy-service）

- `PUT /backup/{code}`：body = 备份 JSON（≤512 KB）。
  校验码格式合法（Base32 字符集 + 长度）→ 存文件。
- `GET /backup/{code}`：返回 JSON；404 = 无此备份。
- `DELETE /backup/{code}`：（可选）删码。
- 限流：按 IP 对 GET 限速（防穷举码空间）；单码写入频率限制。
- 存储：按码散列分目录存文件，无需数据库。

## 客户端流程

- 首次备份：设置 → 备份与恢复 →「生成速记码并上传」→ 展示码 + 复制按钮
  + 明示控制权警告 → 上传。
- 恢复：输入码 → 下载 → 展示「将覆盖以下本地数据」摘要 → 确认后写入
  （设置项逐项覆盖；scheduleUserData 按学号合并进现有分档）。
- 恢复后需触发：主题 / 网格等设置即时生效（已有 notify 机制）；开学日期
  决定恢复后通知 semesterSync 重评估；课表备注 / 自定义课程刷新。
- 多学号：scheduleUserData 带学号映射，恢复时按现有账号分档落位；
  未登录学号的分档数据也照存（下次登录该学号自动生效）。

## 分期

- 一期：速记码 + 上传 / 恢复两个按钮 + 上述契约。纯客户端 + subprojects/go_proxy
  两个接口，规模小。
- 二期（可选）：自动定期备份（用户开启后每次同步后静默上传）；备份
  历史版本（服务器保留最近 N 份）；背景图超限时的压缩策略优化。

## 待确认

1. 背景图是否纳入备份（占体积大头）；不纳入的话恢复后背景图需重选。
2. 恢复覆盖前是否要逐类勾选（仅设置 / 仅课表数据），还是整包覆盖。
3. 服务器落点：subprojects/go_proxy 还是 proxy-service（建议前者，Go 实现简单）。

## 验收标准

- 两台设备间：设备 A 生成码并备份 → 设备 B 输码恢复 → 设置、备注、
  自定义课程、本地调整、开学日期决定与 A 一致。
- 备份体中 grep 不到密码与 Cookie 任何片段。
- 错误码 / 不存在码 → 明确报「未找到备份」；码穷举在限流下不可行。
- 断网时备份 / 恢复有明确错误提示，不损坏本地数据。
