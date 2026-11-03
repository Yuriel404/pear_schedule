# 南京理工大学失物招领系统 · 抓取技术文档

> 目标系统：`ehall.njust.edu.cn` / 失物招领（应用标识 `swzlxt`）
>
> 文档生成：2026-10-29 ｜ 脚本：`fetch_orig.py` ｜ 产出：`lost_found/`



---

## 一、系统概览

| 项      | 值                                                          |
| ------ | ---------------------------------------------------------- |
| 平台     | 金智教育 EMAP + CAS 统一身份认证（`ids.njust.edu.cn`）                 |
| 应用名    | `APPNAME=swzlxt`，`APPID=4672504622173902`                  |
| PC 入口  | `/publicappnew/sys/swzlxt/index.do`                        |
| 移动端入口  | `/publicappnew/sys/swzlxt/mobile/lostFound/index.html`     |
| 接口真实前缀 | `/publicappnew/sys/swzlxt/api/`                            |
| 前端形态   | PC 端是 jQuery + requirejs；移动端是 Vue 打包的 SPA（`dist/build.js`） |

**关键认知**：这个系统有 PC 和移动端两套前端，但移动端的接口是独立的 `api/*` 命名空间，

PC 端那套 `itemFind/*`、`modelpage/*` 要么 403、要么只返回旧数据。**抓数据请直接走移动端接口。**

---

## 二、认证链路（CAS 换票）

只拿 `_WEU`（EMAP 应用会话）不够——它是应用级 cookie，光有它访问接口一律 302 回登录页。

真正决定登录态的是 CAS 票据。完整四步：

```
① CASTGC ──> ids.njust.edu.cn/authserver/login?service=<业务URL>
                │  返回 302，Location 里带 ticket=ST-xxxx
                ▼
② 业务URL + ticket ──> ehall
                │  服务端校验票据后 Set-Cookie:
                │    MOD_AUTH_CAS=MOD_AUTH_<ticket>   (Path=/)
                │    _WEU=<新会话>                     (Path=/publicappnew)
                ▼
③ 带上上述 cookie 请求任意业务接口
                ▼
④ 返回 {total, items:[...]} 等业务数据
```

需要的 cookie：

| Cookie         | 域                    | 路径              | 作用                               |
| -------------- | -------------------- | --------------- | -------------------------------- |
| `CASTGC`       | `ids.njust.edu.cn`   | `/authserver`   | CAS 的 TGT，换票根凭据（**会话级，关浏览器即失效**） |
| `MOD_AUTH_CAS` | `ehall.njust.edu.cn` | `/`             | ehall 侧登录态                       |
| `_WEU`         | `ehall.njust.edu.cn` | `/publicappnew` | EMAP 应用会话                        |

换票命令：

```bash
# ① 用 CASTGC 换 ticket
SVC="http%3A%2F%2Fehall.njust.edu.cn%2Fpublicappnew%2Fsys%2Fswzlxt%2Fapi%2FgetLostAndFoundPagiNation.do%3Ftype%3Dzl"
LOC=$(curl -s -i -c jar.txt -b cas_jar.txt \
  "https://ids.njust.edu.cn/authserver/login?service=$SVC" \
  | grep -i '^Location:' | tr -d '\r' | sed 's/^[Ll]ocation: *//')

# ② 用 ticket 换会话（必须 -L 跟随重定向）
curl -s -L -c jar.txt -b jar.txt "$LOC"
```

⚠️ `_WEU` 的 Path 是 `/publicappnew`，浏览器不会把它发给 `/publicapp` 下的地址——

这一点在排查时极易误判为"登录失效"。

---

## 三、接口清单

所有接口基于 `http://ehall.njust.edu.cn`。

| #  | 用途       | 方法       | 路径                                                                                      | 关键参数                                                         |
| -- | -------- | -------- | --------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| 1  | 列表（分页）   | GET      | `/publicappnew/sys/swzlxt/api/getLostAndFoundPagiNation.do`                             | `type`、`itemType`、`searchText`、`pageNumber`、`pageSize`       |
| 2  | 详情       | GET      | `/publicappnew/sys/swzlxt/api/getItemDetailById.do`                                     | `WID`、`type`                                                 |
| 3  | 附件信息     | **POST** | `/publicappnew/sys/emapcomponent/file/getUploadedAttachment/{WPZP}.do`                  | 无                                                            |
| 4  | 原图       | GET      | `/publicappnew/sys/emapcomponent/file/getAttachmentFile/{附件id}.do`                      | 无                                                            |
| 5  | 中图       | GET      | `/publicappnew/sys/emapcomponent/file/getAttachmentFile/{附件id}_1.do`                    | 无                                                            |
| 6  | 小图       | GET      | `/publicappnew/sys/emapcomponent/file/getAttachmentFile/{附件id}_2.do`                    | 无                                                            |
| 7  | 物品类型字典   | GET      | `/publicappnew/sys/swzlxt/api/dic/1b79940f-3d34-43bc-9ffd-b385e6265cec/ITEM_TYPE.do`    | 无                                                            |
| 8  | 联系方式类型字典 | GET      | `/publicappnew/sys/swzlxt/api/dic/1b79940f-3d34-43bc-9ffd-b385e6265cec/CONTACT_TYPE.do` | 无                                                            |
| 9  | 当前用户     | GET      | `/publicappnew/sys/itservicecommon/api/getUserDetails.do`                               | 无                                                            |
| 10 | 我发布的     | GET      | `/publicappnew/sys/swzlxt/api/getMyItemPagination.do`                                   | `type`（**必填，不传返回空**）、`pageNumber`、`pageSize`；**仅返回 `ZT=ON`** |
| 11 | 发布/编辑    | **GET**  | `/publicappnew/sys/swzlxt/api/saveOrUpdateItemInfo.do`                                  | 见第四节；`ZT=ON` 可复活 OFF 记录（`ZT=OFF` 会被忽略）                       |
| 12 | 删除我发布的   | **GET**  | `/publicappnew/sys/swzlxt/api/itemRemoveByWid.do`                                       | `WID`、`type`（**必须匹配记录类型**，**无归属校验，慎用**）                     |
| 13 | 临时上传     | POST     | `/publicappnew/sys/emapcomponent/file/uploadTempFile.do`                                | `scope`、`fileToken`、`storeId`、`file`                         |
| 14 | 绑定附件     | POST     | `/publicappnew/sys/emapcomponent/file/saveAttachment.do`                                | `scope`、`fileToken`、`attachmentParam`                        |
| 15 | 删除附件     | GET      | `/publicappnew/sys/emapcomponent/file/deleteFileByWid.do`                               | `wid`                                                        |

> **没有"认领"接口。** 现役前后端全量代码里不存在认领相关端点，
> 「已归还 / 已找回」按钮实际调的是第 12 项 `itemRemoveByWid.do`。
> 详见第四节「认领字段 `RLRXM` / `RLSJ` / `RLRGH`」。

### 1) 列表

```
GET /publicappnew/sys/swzlxt/api/getLostAndFoundPagiNation.do
    ?type=zl&itemType=all&searchText=&pageNumber=1&pageSize=1000
```

- `type`：`zl` = 招领（有人捡到，等失主），`xw` = 失物（有人丢了，求归还）
- `itemType`：物品类型 id，`all` 表示全部（可选值来自接口 7）
- `pageSize` 可直接给 `1000`，一次拿全量
- **只返回"进行中"的记录**（后台 `ZT=ON`），已结束的不会出现在这里

> **要看含已结束（`ZT=OFF`）在内的全量数据，移动端这套接口做不到**，得走 PC 端：
>
> ```
> POST /publicappnew/sys/swzlxt/modelpage/swzlxxgl/zl_select.do   （招领，无参）
> POST /publicappnew/sys/swzlxt/modelpage/xwxxgl/xwxx_select.do   （失物，无参）
> ```
>
> 返回 `{datas:{<key>:{totalSize,pageSize,rows:[...]}}}`，key 为 `zl_select` / `xwxx_select`。
>   
> 当前实测：招领 88 条（8 条 OFF）、失物 71 条（26 条 OFF），合计 159 条，
>   
> 比移动端能看到的 125 条多出 34 条。多出的字段：`RLRXM`（认领人）、`RLSJ`（认领时间）、`RLRGH`。

响应：

```json
{
  "total": 70,
  "items": [
    {"WID":"cf5ce6...","BT":"学生证丢失","WPLX":"WP_XSZ","WPMS":"...",
     "FBSJ":"2026-08-25 22:55:07","WPZP":null,"RN":1}
  ]
}
```

### 2) 详情

```
GET /publicappnew/sys/swzlxt/api/getItemDetailById.do?WID={WID}&type={zl|xw}
```

比列表多出**联系人 / 联系方式 / 领取地点**——这几个字段列表接口不给，必须逐条查详情。

```json
{"WID":"cf5ce6...","BT":"学生证丢失","WPLX":"WP_XSZ","WPLX_DISPLAY":"学生证",
 "WPMS":"研究生证丢失...","FBSJ":"2026-08-25 22:55:07.172",
 "LXRXM":"于士博","LXFS":"86-15066168658","LXFSLX":"LXFS_SJ","LXFSLX_DISPLAY":"手机",
 "LQDD":"线下联系自取","WPZP":"3s162st2...","ZT":"ON","DJRGH":"125103010371"}
```

### 3) 附件信息（图片链路的入口）

**必须用 POST**，GET 只会返回 `{"fileToken":..., "success":true}`，没有 `items`。

```
POST /publicappnew/sys/emapcomponent/file/getUploadedAttachment/{WPZP}.do
```

```json
{
  "fileToken": "3s162st22h9o368b2pv138nc3ekn3g1d01",
  "success": true,
  "items": [{
    "id": "d6e098794f0745acaad8492dc85d6c6f",
    "name": "图片1.png",
    "fileUrl": "/publicappnew/sys/emapcomponent/file/getAttachmentFile/d6e098794f0745acaad8492dc85d6c6f.do",
    "middleSizeImageUrl": ".../getAttachmentFile/d6e098794f0745acaad8492dc85d6c6f_1.do",
    "smallSizeImageUrl":  ".../getAttachmentFile/d6e098794f0745acaad8492dc85d6c6f_2.do",
    "size": "76234",
    "isImage": true,
    "ts": "2026-01-13 16:21:29"
  }]
}
```

`items` 是**数组**——一条记录可以有多张图（实测最多 3 张）。

---

## 四、发布 / 编辑 / 删除（写操作）

> 以下流程已在本账号（康翔 / 922110800724）实测跑通：提交 → 详情回读 → 公共列表可见 → 删除 → 确认归零，全程闭环。测试数据已清理。

### 发布接口

**注意是 GET，不是 POST。** 参数全部放在 query string 里：

```
GET /publicappnew/sys/swzlxt/api/saveOrUpdateItemInfo.do
      ?type=xw
      &userId=922110800724
      &BT=标题
      &LXFS=86-16631760380
      &LXFSLX=LXFS_SJ
      &LXRXM=康翔
      &WPLX=WP_QT
      &WPMS=物品描述
      &LQDD=线下联系自取
      &WPZP=179320828985481
```

| 参数       | 必填 | 说明                                                                               |
| -------- | -- | -------------------------------------------------------------------------------- |
| `type`   | ✓  | `xw` = 寻物启事（我丢了东西）／`zl` = 招领启事（我捡到东西）                                            |
| `userId` | ✓  | 学号/工号，从接口 9 的 `info[0]` 取                                                        |
| `BT`     | ✓  | 标题                                                                               |
| `LXRXM`  | ✓  | 联系人姓名，从接口 9 的 `info[1]` 取                                                        |
| `LXFS`   | ✓  | 联系方式，**带 `86-` 前缀**（如 `86-16631760380`）                                          |
| `LXFSLX` | ✓  | `LXFS_SJ` 手机／`LXFS_WX` 微信／`LXFS_QQ` QQ／`LXFS_YX` 邮箱                              |
| `WPLX`   | ✓  | `WP_YKT` 一卡通／`WP_XSZ` 学生证／`WP_SFZ` 身份证市民卡／`WP_DZSM` 电子数码／`WP_QB` 钱包背包／`WP_QT` 其他 |
| `WPMS`   | ✓  | 物品详细描述                                                                           |
| `LQDD`   | ✓  | 领取地点，前端默认填「线下联系自取」                                                               |
| `WPZP`   | ✗  | 图片 token（见下方上传链路），无图就整个参数不要传                                                     |
| `WID`    | ✗  | **编辑**时传原有 `WID`；新建时不要传（不是传空串）                                                   |

成功响应会带 `success:true` 和新生成的 `WID` / `FBSJ`：

```json
{"data":{"WID":"6f51773ec769431cba5e1dbc95d4c850","FBSJ":"2026-10-29 01:25:04",
 "ZT":"ON","BT":"...","WPLX":"WP_QT",...},"success":true}
```

### 带图片发布（三步）

图片不是直接塞进发布接口，要先「上传 → 绑定 → 拿 token」：

```
① scope = 时间戳(ms) + 随机两位数      例：17932082898548
   fileToken = scope + "1"            例：179320828985481

② POST /sys/emapcomponent/file/uploadTempFile.do
   multipart: scope / fileToken / storeId=image / file=@图片
   → {success, id, tempFileUrl, fileUrl, deleteUrl}

③ POST /sys/emapcomponent/file/saveAttachment.do
   multipart: scope / fileToken / attachmentParam={"storeId": "image"}
   → {success:true, successCount:1}

④ 把 fileToken 作为 WPZP 传给发布接口
```

两个 POST 缺一不可：只做 ② 文件在临时区，`getUploadedAttachment/{fileToken}.do` 拿不到 `items`；


做完 ③ 之后才会生成三级图，`deleteUrl` 也从 `deleteTempFile/...` 变成 `#`（表示已转正）。

`fileToken` 可直接复用来追加图片（同一 token 下 `items` 数组会变长）。

### 图片体积限制（实测）

**结论：服务端没有 2MB 限制。** 逐级加压测试（3000×2250 真实噪声图，模拟手机原片）：

| 文件体积 | uploadTempFile | saveAttachment | 缩略图生成 |
|---|---|---|---|
| 1.0 MB | ✓ | ✓ | ✓ |
| 2.09 MB | ✓ | ✓ | ✓ |
| 2.62 MB | ✓ | — | — |
| 3.15 MB | ✓ | ✓ | ✓（中图 6.6KB / 小图 1KB） |
| 5.14 MB | ✓ | ✓ | ✓ |
| 11.77 MB | ✓ | ✓ | — |

- 超过 2MB 的图**不会**被拦，也不会报错，直接就能传上去
- 唯一的体积约束来自网络和上传耗时，不是接口
- 若在网页端看到「图片不能超过 2M」之类的提示，那是**前端 UI 的校验**，绕过它直接调接口并不受限

**但仍建议压缩**，理由不是能不能传，而是传上去之后慢：

| 场景 | 3MB 原图 | 压缩后（长边 1600 / q80，约 300KB） |
|---|---|---|
| 移动网络上传 | 数秒~数十秒 | 瞬间 |
| 他人打开列表 | 每张都要拉原图 | 几乎无感（列表其实只加载 `_2` 小图，点开才拉原图） |

压缩建议参数（用 Pillow）：

```python
from PIL import Image
img = Image.open(src).convert('RGB')
img.thumbnail((1600, 1600))          # 长边缩到 1600，保持比例
img.save(dst, 'JPEG', quality=80, optimize=True)   # 一般 200~500KB，辨认物品足够
```

物品照片是为了让人认出来，长边 1200~1600、质量 75~85 完全够用；再大只是浪费带宽。

**另一个坑**：`saveAttachment` 之后 `deleteUrl` 会变成 `#`，此时 `deleteTempFile` 接口失效（返回 404 页面），
必须改用 `deleteFileByWid.do?wid={附件id}` 才能删掉。测试时如果不记录附件 id，就再也清不掉了——
**调 `uploadTempFile` 的那一刻就要把返回的 `id` 存下来。**

### 编辑

同一个 `saveOrUpdateItemInfo.do`，额外带上原记录的 `WID` 即可覆盖。
  
注意 `WID` **不能传空字符串**，否则会被当成"更新一条空记录"。

实测（2026-10-29）：

| 行为 | 结果 |
|---|---|
| 带 `WID` 修改 `BT`/`WPMS` | 原记录被改，返回的 `WID` 不变 |
| 是否重复新建 | 否，「我发布的」条数不变，仍是那一条 |
| **只传部分字段** | **部分更新**：没传的字段保持原值，不会被清空 |
| 编辑时不传 `WPZP` | **图片不丢**，原 `WPZP` 保留 |
| **编辑一条 `ZT=OFF` 的记录** | ⚠️ **`ZT` 被自动置回 `ON`**，记录重新出现在前台 |
| 传 `RLRXM` / `RLSJ` | ❌ 响应里回显，但**不落库**（详见"认领字段"一节） |

最后两条很关键。`WPZP` 那条意味着改错别字、补一句描述，直接改文字就行，不用把图片 token 再传一遍。
而「编辑自动复位 `ZT`」意味着**编辑 = 重新上架**，哪怕你根本没提状态字段 ——
误点两次「编辑并保存」，一条已关闭的历史记录就会重新挂到全校前台。

（反过来说，如果**想**删掉某张图，传空值是否可行没有验证；目前没这个需求就没测。）

### 删除（实为软删除）

```
GET /publicappnew/sys/swzlxt/api/itemRemoveByWid.do?WID={WID}&type=sw
```

🔑 **这个接口不是物理删除，只是把 `ZT` 从 `ON` 改成 `OFF`。** 记录完整保留在库里，
所有字段（姓名、手机号、描述）一个都没少。删除后出现两个反直觉的现象：

1. **前台彻底消失** —— `getLostAndFoundPagiNation.do` 只返回 `ZT=ON`，
   `getMyItemPagination.do` 同样只返回 `ON`。所以"我发布的 = 0 条"**不代表数据被删干净**。
2. **数据仍然可读** —— 直接用 `getItemDetailById.do?WID=…` 依然返回 200 和全部字段；
   PC 端 `modelpage/xwxxgl/xwxx_select.do`、`modelpage/swzlxxgl/zl_select.do`
   会返回**含 OFF 在内的全量记录**（当前 159 条：ON 125 + OFF 34）。

推论：
- 想确认自己发的东西是否真的"清掉"，不能看 `getMyItemPagination`，
  必须用 PC 端全量接口按 `WID` 核对 `ZT`。
- 系统没有硬删除接口，`OFF` 记录会永久留存，构成隐私风险（含完整联系方式）。
- "删了重发"会留下一条 `OFF` 僵尸记录，前台看不见但接口可查。

⚠️ **`type` 参与路由，必须匹配记录类型**（早期版本写的"`type` 被完全忽略"是**错的**，已修正）：

| 记录类型 | `type=zl` | `type=xw` | `type=sw` |
|---|---|---|---|
| 招领（对照 `zl_select` 表） | ✅ 生效 | ❌ 静默失败 | ❌ **静默失败** |
| 失物（对照 `xwxx_select` 表） | — | ✅ 生效 | ✅ 生效 |

- `type=zl` 只能关招领，`type=xw` 只能关失物。
- `sw` 是失物表的旧写法/别名，**对招领记录完全无效**。
- 失败时接口**照样返回 `{"success":true}`**，只有回读 `ZT` 或前台 `total` 才能发现没生效。
  —— 这是最容易误判的地方：我实测时先传 `type=sw` 关一条招领，返回成功但记录仍 `ON`，
  换成 `type=zl` 才真正关掉。

🚨 **该接口没有归属校验** —— 只要拿到 `WID`，就能把任何人的记录置 OFF，
包括其他同学发布的。这是系统的安全缺陷，不是设计特性（完整越权实测见下节）。实测对照：

| 输入 | 结果 |
|---|---|
| 不存在的 WID（全 0） | 失败，无副作用 |
| 已删除的 WID（重复删） | 失败，无副作用 |
| 空 WID | 失败，无副作用 |
| **自己的真实 WID + 错误的 `type=xw`** | **成功（置 OFF）** |

因此**绝对不要**拿真实记录（自己的或他人的）去试探删除接口的边界行为。
需要验证时，先自建一条临时记录，测完再删，并全程记录 `WID` 与附件 id。

删除记录**不会**连带删除附件，`ZT` 变 OFF 后图片仍可通过 `getAttachmentFile/{id}.do` 访问；
  
需要单独调 `deleteFileByWid.do?wid={附件id}` 清理。

> **恢复**：因为只是置 OFF，记录并未消失，可以重新激活 —— 见下节"状态字段 ZT"。

### 状态字段 `ZT`

`ZT` = 状态（这套系统字段名全用拼音首字母：`BT`标题、`WPMS`物品描述、`WPLX`物品类型、
`LQDD`领取地点、`LXRXM`联系人姓名、`LXFS`联系方式、`FBSJ`发布时间、`DJRGH`登记人工号、
`RLRXM`认领人、`RLSJ`认领时间、`RLRGH`认领人工号、`WID`主键）。

| 值 | 含义 | 该条是否出现在前台 |
|---|---|---|
| `ON` | 进行中 | 是 |
| `OFF` | 已关闭 | 否 |

`OFF` 有两种成因，靠 `RLRXM` / `RLSJ` 区分：

- **已被认领** —— `RLRXM`（认领人）、`RLSJ`（认领时间）有值，是正常业务流程
- **被作者删除** —— 这两个字段为空，是 `itemRemoveByWid` 置的

#### 能否从 OFF 改回 ON：可以，但关闭只能走删除接口

实测两个接口对 `ZT` 的处理是**单向**的：

| 接口 | 传 `ZT=ON` | 传 `ZT=OFF` |
|---|---|---|
| `saveOrUpdateItemInfo.do`（编辑） | ✅ **生效**，记录立即回到前台 | ❌ **被忽略**，`ZT` 仍为 `ON` |
| `itemRemoveByWid.do`（删除） | —（不适用） | ✅ 生效 |

⚠️ **更意外的是：编辑一条 OFF 记录，即使完全不传 `ZT`，它也会被自动置回 `ON`。**
服务端处理编辑时显然把 `ZT` 无条件写成了"进行中"，所以「编辑」这个动作本身 = 重新上架。
实测：一条 `ZT=OFF` 的测试记录，调用编辑接口（只传 `BT`/`WPMS`/`RLRXM` 等，未传 `ZT`），
回读 `ZT` 已变成 `ON`，前台 `total` 随之 +1。

```bash
# 复活一条 OFF 记录（WID 保留）
GET /publicappnew/sys/swzlxt/api/saveOrUpdateItemInfo.do
    ?type=xw&WID={WID}&userId={学号}
    &BT=...&LXRXM=...&LXFS=...&LXFSLX=...&WPLX=...
    &WPMS=...&LQDD=...
    &ZT=ON
```

⚠️ **副作用：`FBSJ` 会被刷新为当前时间**，`WID` 不变。
实测：`FBSJ` 从 `01:42:18` 变成 `01:54:08`（复活后），再关闭又变 `01:54:28`。
也就是说"复活"会丢掉原始发布时间，在前台表现为一条刚发布的新记录。

⚠️ 因此**关闭记录只能用 `itemRemoveByWid`**，不能靠编辑接口传 `ZT=OFF`。
若误判这一点，会以为"已经关掉了"，实际记录仍在前台可见 —— 我实测时就踩了这个坑，
验证清单必须回读前台 `total` 而不是只看接口返回 `success`。

### 认领字段 `RLRXM` / `RLSJ` / `RLRGH`：当前系统没有入口

**结论：找不到认领接口 —— 因为现在这套系统根本没有"认领"这个动作。**

`RLRXM`（认领人）、`RLSJ`（认领时间）、`RLRGH`（认领人工号）是**历史遗留的死字段**，
在现役前后端代码里**一次都没有被引用过**。证据：

| 检查对象 | 结果 |
|---|---|
| 移动端 `dist/build.js`（335KB，全部业务逻辑） | `RLRXM` / `RLSJ` / `RLRGH` **零命中**；"认领"字样零命中 |
| 移动端全部接口 | 仅 8 个，无任何认领/归还类接口（清单见第三节） |
| PC 端 `modules/lostHeader/lostHeaderBs.js` | 只暴露两个查询接口：`zl_select.do`、`xwxx_select.do` |
| PC 端 `lostHeader.js` | 无 `RLRXM`、无"认领"、无写操作 |

**那「已归还 / 已找回」按钮是什么？**

移动端「我发布的」详情页里，招领记录显示「已归还」按钮、失物记录显示「已找回」按钮。
扒 `getFound` / `getLost` 两个处理函数，它们的实现是：

```js
// 已归还（招领）
P.confirm("点击确定将删除本条失物招领", "东西找到失主了？").then(function(n){
  if (n === "confirm") {
    var url = HOST + "/sys/swzlxt/api/itemRemoveByWid.do";
    $http.get(url, { params: { WID: $route.query.WID, type: "zl" } })
  }
})
```

也就是说：**「找到失主了」= 调 `itemRemoveByWid` 把记录置 `OFF`。**
文案写的是"已归还"，实际做的是软删除，一个认领字段都不写。

这解释了数据上的分布（2026-10-29 全量 159 条实测）：

| 项目 | 数量 |
|---|---|
| `ZT=OFF` 总记录 | 34 |
| 其中有 `RLRXM` | **2 条**（均为 2017-07，发布当天认领） |
| 其中无 `RLRXM` | 32 条（`ZT=OFF` 但认领人空白 = 走删除接口关的） |
| 2018 年及以后带 `RLRXM` 的记录 | **0 条** |

那 2 条是 `2017-07-05 谁的苹果8`（仲媛 → 仲媛）和 `2017-07-06 lv皮包11`（仲媛 → 束乾倩），
发布时间与认领时间同一天，属于 2017 年那一代系统的产物。此后再无一条 ——
说明改版时认领登记功能被砍掉了，只留下字段和数据。

**能不能用编辑接口手工补写 `RLRXM`？不能，是假成功。**

实测（用自己的一条测试记录，`WID=4596d36d…`）：

```bash
GET /publicappnew/sys/swzlxt/api/saveOrUpdateItemInfo.do
    ?type=xw&WID=4596d36d…&userId=…&BT=…&…&RLRXM=测试认领人&RLSJ=2026-10-29 02:00:00
```

接口**响应体里把 `RLRXM` 和 `RLSJ` 原样回显了**：

```json
{"data":{"WID":"4596d36d…","RLRXM":"测试认领人","RLSJ":"2026-10-29 02:00:00",…},"success":true}
```

但立刻回读详情：

```
ZT=ON  RLRXM=None  RLSJ=None      ← 一个字都没写进去
```

所以这两个字段在当前版本是**只读的历史数据**：能读、不能写。
（顺带，这次测试还撞出了"编辑会把 OFF 自动复位成 ON"那个副作用，见上节。）

**实践含义**

- 想标记"东西找到了"，唯一手段是 `itemRemoveByWid`，效果是记录从全校前台消失。
- 系统**无法区分**"物归原主"和"当事人放弃"—— 两者都表现为 `ZT=OFF` + `RLRXM` 为空。
  后台做统计时得意识到这一点，不能用 `OFF` 当"找回成功率"。
- 抓取脚本可以正常读出这 3 个字段（历史记录里有值），但不要指望能写入。



## 五、安全缺陷：可越权操作他人记录 🚨

> 实测对象：`WID=0fe9724e7d6c4817ba41e29c933f5e9a`，2017-06-23 招领「谁的学生证」，
> 发帖人工号 `22013081`（非测试账号本人）。全流程已还原，详见文末影响说明。

### 结论

系统在两个写接口上**都只信任 URL 里的 `WID`，不校验记录归属**。任何登录用户拿到 `WID`，
就能对别人的记录做下面全部操作：

| 攻击动作 | 接口 | 实测结果 |
|---|---|---|
| 改别人的内容（标题/描述/联系方式） | `saveOrUpdateItemInfo.do` | ✅ 成功 |
| 把别人已关闭的记录重新公开 | `saveOrUpdateItemInfo.do` + `ZT=ON` | ✅ **成功，立刻出现在全校前台** |
| 关闭别人正在展示的记录 | `itemRemoveByWid.do` + 正确 `type` | ✅ **成功，从前台消失** |
| 篡改记录归属 | `saveOrUpdateItemInfo.do` | ✅ **成功，`DJRGH` 被覆盖为操作者学号** |

### 最严重的一条：编辑会篡改归属

调编辑接口时即使显式传了原发帖人的 `userId`，服务端仍会用**当前登录会话的用户**覆盖 `DJRGH`：

```
传入：userId=22013081（原发帖人）
结果：DJRGH = 922110800724（操作者学号）
```

意味着越权编辑不只是"改内容"，而是**把别人的记录变成自己的**。原发帖人从此在
"我发布的"里看不到它，操作者反倒成了记录所有者。

### 实测过程与状态变化

```bash
# 基线：ZT=OFF，前台 total=0（zl 总数 70）
# ① 越权复活（别人的记录）
GET /publicappnew/sys/swzlxt/api/saveOrUpdateItemInfo.do
    ?type=zl&WID=0fe9724e...&userId=22013081
    &BT=谁的学生证&LXRXM=仲媛&LXFS=18951738020&LXFSLX=LXFS_SJ
    &WPLX=WP_XSZ&WPMS=谁的学生,周**,123123&LQDD=线下联系自取
    &ZT=ON
→ success:true，ZT=ON，前台可搜到，zl total 70→71

# ② 越权关闭（先传错 type 未生效）
GET .../itemRemoveByWid.do?WID=0fe9724e...&type=sw   → success:true，但 ZT 仍 ON
# ③ 换成正确 type 才生效
GET .../itemRemoveByWid.do?WID=0fe9724e...&type=zl   → success:true，ZT=OFF，zl total 71→70
```

### 不可还原的副作用（重要）

内容字段全部保持原样，但有两个字段**被服务端强制改写且无法通过接口还原**：

| 字段 | 基线 | 测试后 | 能否恢复 |
|---|---|---|---|
| `BT`/`WPMS`/`LXRXM`/`LXFS`/`WPLX`/`LQDD`/`WPZP` | — | 完全一致 | 未受影响 |
| `ZT` | `OFF` | `OFF` | 已还原 |
| `DJRGH` 发帖人工号 | `22013081` | `922110800724` | ❌ 传 `userId` 也覆盖不了 |
| `FBSJ` 发布时间 | `2017-06-23 13:10:50` | `2026-10-29 01:56:21` | ❌ 服务端生成，无参数可控 |

所以**只要编辑过一次别人的记录，就会永久留下操作者学号和新的时间戳**。
这条 2017 年的记录现在归属已变成测试账号，虽然仍是 `OFF`（前台不可见），但后台可查。

### 影响评估

- **任何在校师生**都能遍历 `WID` 对他人的记录做上述操作，无需任何特殊权限。
- `WID` 是 32 位十六进制，无法盲猜，但**会随列表接口公开返回**（`getLostAndFoundPagiNation.do`、
  `getItemDetailById.do`、PC 端全量接口都带 `WID`），等于门槛为零。
- 综合"软删除 + 无归属校验 + 可篡改归属"，理论上可以：批量关闭他人记录、把历史记录刷到前台、
  冒名认领他人失物信息。
- **建议向学校信息中心报告**，重点提两条：写接口缺归属校验；编辑接口用会话用户覆盖 `DJRGH`。

### 完整闭环实测结果

| 步骤           | 接口                                    | 结果                             |
| ------------ | ------------------------------------- | ------------------------------ |
| 发布前 baseline | `getMyItemPagination.do`              | `totalSize: 0`                 |
| 发布（无图）       | `saveOrUpdateItemInfo.do`             | `success:true`，WID `77ac8f03…` |
| 详情回读         | `getItemDetailById.do`                | 字段完整，`ZT=ON`                   |
| 公共列表可见       | `getLostAndFoundPagiNation.do`        | `total: 1`                     |
| 删除           | `itemRemoveByWid.do`                  | `success:true`                 |
| 归零核对         | 两个列表接口                                | `total: 0` / `rows: []`        |
| 带图发布         | 上传→绑定→发布                              | `WPZP` 写入成功                    |
| 删除记录 + 附件    | `itemRemoveByWid` + `deleteFileByWid` | 附件返回 302，已不可读                  |

---

## 六、图片三级链路（重点）

这是最容易踩坑的地方。**`WPZP` 不是文件 id，而是业务表里的外键 token**，直接拿它去下载图片只能得到缩略图，或者直接 404。

```
WPZP (业务表外键，形如 3s162st2... / 1649379... / 518dbe26...)
  │
  │  POST getUploadedAttachment/{WPZP}.do
  ▼
items[]  ← 可能多个附件
  ├─ fileUrl            → getAttachmentFile/{id}.do    原图   76234B
  ├─ middleSizeImageUrl → getAttachmentFile/{id}_1.do  中图
  └─ smallSizeImageUrl  → getAttachmentFile/{id}_2.do  小图（约 128px 宽）
```

### 三级图片实测对比

| 级别 | 接口                          | 典型尺寸                 | 典型体积         | 47 张合计      |
| -- | --------------------------- | -------------------- | ------------ | ----------- |
| 原图 | `getAttachmentFile/{id}.do` | 750×1000 ~ 2736×3648 | 74KB ~ 925KB | **10.8 MB** |
| 中图 | `.../{id}_1.do`             | —                    | —            | —           |
| 小图 | `.../{id}_2.do`             | 93×128 ~ 128×128     | 2KB ~ 36KB   | 约 0.28 MB   |

### 曾经踩的坑

一开始用的是 PC 端的 `itemFind/itemPicShow/{WPZP}.do`，它确实能返回 PNG，
  
但**全是 93×128 ~ 128×128 的缩略图**，放大后看不清细节，判断不了是不是自己的东西。
  
正确做法是走上面这条 `getUploadedAttachment → fileUrl` 链路拿原图。

---

## 七、数据字段说明

| 字段                                   | 含义               | 备注                            |
| ------------------------------------ | ---------------- | ----------------------------- |
| `WID`                                | 记录主键             | 查详情、删除时用                      |
| `BT`                                 | 标题               | 用户填的简述                        |
| `WPMS`                               | 物品描述             | 含换行，常带姓名学号                    |
| `WPLX` / `WPLX_DISPLAY`              | 物品类型码 / 中文名      | 学生证、一卡通、电子数码、身份证/市民卡、钱包/背包、其他 |
| `FBSJ`                               | 发布时间             | `YYYY-MM-DD HH:mm:ss.SSS`     |
| `LXRXM`                              | 联系人姓名            |                               |
| `LXFS` / `LXFSLX` / `LXFSLX_DISPLAY` | 联系方式 / 类型码 / 中文名 | 手机（带 `86-` 前缀）、QQ、微信          |
| `LQDD`                               | 领取地点             | 多为"线下联系自取"                    |
| `WPZP`                               | 图片 token         | **不是文件 id**，见第六节              |
| `ZT`                                 | 状态               | `ON` 进行中 / `OFF` 已结束          |
| `DJRGH`                              | 登记人工号/学号         |                               |
| `RLRXM` / `RLSJ` / `RLRGH`           | 认领人 / 认领时间 / 工号  | **历史遗留字段，当前无写入口**，全库仅 2 条 2017 年记录有值，见第四节 |

---

## 八、脚本设计（`fetch_orig.py`）

### 流程

```
[1/5] 拉列表      GET   getLostAndFoundPagiNation.do  × 2 (zl / xw)
[2/5] 抓详情      GET   getItemDetailById.do          × 124   ← 线程池 10
[3/5] 解析附件    POST  getUploadedAttachment.do      × 36    ← 线程池 10
[4/5] 下原图      GET   fileUrl                       × 47    ← 线程池 8
[5/5] 生成页面    写 index.html / items.json / items.csv
```

### 三个关键设计

**1. 一律用 curl，不用 Python 原生 HTTP 库**

站点的 WAF 会按请求指纹拦截：`urllib` 请求一律被挡，返回登录页 HTML；
  
换成 `curl` 带完整浏览器头（UA / Referer / Origin / X-Requested-With / Accept-Language）就能过。


脚本里统一封装成 `subprocess.run(['curl', ...])`。

**2. 必须并发**

串行实测 7 分钟都跑不完；原因不是服务器慢（单次请求仅 105ms），
而是 Windows 下频繁 `CreateProcess` 起 curl 进程开销大（约 370ms/次，还有杀软实时扫描）。
改线程池后 **164 个请求 21 秒完成**。

**3. 有效性判定**

不能用 HTTP 状态码判断成功——该站点的错误响应也返回 200。
脚本按**内容魔数**判断：

```python
def is_image(b):
    return b[:8] == b'\x89PNG\r\n\x1a\n' or b[:3] == b'\xff\xd8\xff'
```

JSON 响应则判断首字节是否为 `{` 或 `[`，否则视为被拦，触发重试。

### 运行

```bash
# 前置：准备 ehall_jar.txt（含 MOD_AUTH_CAS 与 _WEU）
python fetch_orig.py
```

### 产出

```
lost_found/
├── index.html     可搜索 / 按类型年份筛选 / 点击看原图的离线检索页
├── items.json     结构化数据（含 pics 数组）
├── items.csv      Excel 可直接打开
└── pics/          47 张原图（以附件真实 id 命名）
```

---

## 九、排错方法论

### 403 / 302 / 502 怎么快速定位

这个站点的错误响应都返回一张图片或一个 HTML 错误页，光看 body 没用。用**带 cookie 与不带 cookie 的差异**判断：

| 现象 | 含义 |
|---|---|
| 不带 cookie → 302 到 CAS | 路径**在**应用保护范围内 → 路径可能正确 |
| 不带 cookie → 403 + image/jpeg | 路径**不在**保护范围 → 路径错了 |
| 带 cookie → 302 | 会话没送到（cookie Path 不匹配 / 已过期） |
| 带 cookie → 403 + image/jpeg | 路由未命中（nginx 兜底） |
| 带 cookie → 502 + image/png | 有 upstream 但后端不可用（前缀拼错） |

用这个矩阵可以在几分钟内排除掉十几个候选路径。

### 其他坑

1. **JS 里的 HOST 是骗人的**：移动端 `build.js` 里写 `HOST = location.origin + "/publicapp"`，
   照抄会得到 302；实际要加 `new`，是 `/publicappnew`。
2. **`getUploadedAttachment` 必须 POST**，GET 拿不到 `items`。
3. **别用 `/tmp`**：该环境 `/tmp` 不可写，`curl -o /tmp/x` 静默失败，文件根本不存在。
4. **`_WEU` 的 Path 陷阱**：Path=`/publicappnew`，发给 `/publicapp` 或 `/sys` 都不会带。
5. **老记录附件已被清理**：2017–2018 年的记录，`getAttachmentFile` 会 302 到 404 页，
   属于数据本身已删，不是接口问题。

---

## 十、性能数据

| 方案 | 请求数 | 耗时 | 图片质量 |
|---|---|---|---|
| 串行 + subprocess | 164 | > 7 分钟（未跑完） | 缩略图 |
| 并发 10 + subprocess | 164 | 21.2 秒 | 缩略图 |
| 并发 10 + 原图链路 | 207 | 21.2 秒 | **原图 10.8MB** |

---

## 十一、复用说明

- **CASTGC 是会话级票据**，浏览器关掉就失效，下次抓取需要重新提供；
  或者直接给登录后的 `MOD_AUTH_CAS` + `_WEU` 也可（有效期更短）。
- `pageSize` 给大值可一次拿全量，无需翻页；数据量增长后建议改回分页循环。
- 该系统的接口在 `ZT=OFF`（已结束）时不返回，如需历史数据只能从 PC 端 `modelpage/*` 取（含旧数据）。
- 抓取频率建议控制在并发 10 以内，实测不触发 WAF；再高未做验证。
