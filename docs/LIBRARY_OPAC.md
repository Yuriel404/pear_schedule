# 图书馆 OPAC 接口（202.119.83.14:8080/uopac）

> 实测时间：2026-10-28。全部接口**无需登录**，也没有验证码；服务端是 PHP + nginx，
> 前端是 AngularJS 的 SPA（`search_adv.php` + `#/result`）。
> 本文只记录**实际验证过**的用法，参数取值来自页面自身的 `ajax_adv_info.php`。

## 0. 会话

第一次请求任意页面会下发 `PHPSESSID`。实测**不带 Cookie 也能查到数据**，但带上更稳妥
（页面自己的 ajax 都带）。建议一次会话内复用同一个 `PHPSESSID`。

```
GET http://202.119.83.14:8080/uopac/opac/search_adv.php
→ Set-Cookie: PHPSESSID=...
```

## 1. 检索

```
POST http://202.119.83.14:8080/uopac/opac/ajax_search_adv.php
Content-Type: application/json
Referer: http://202.119.83.14:8080/uopac/opac/search_adv.php
```

请求体（字段全部必填，缺一个都可能返回空响应）：

```json
{
  "searchWords": [
    { "fieldList": [ { "fieldCode": "", "fieldValue": "数据结构" } ] }
  ],
  "filters": [],
  "limiter": [],
  "sortField": "relevance",
  "sortType": "desc",
  "pageSize": 20,
  "pageCount": 1,
  "locale": "zh_CN",
  "first": true
}
```

- `fieldCode`：**任意词用空串 `""`**（页面下拉默认项的 value 就是空）。
  传 `"any"` 会返回空响应 —— 这是最容易踩的坑。
- `fieldValue`：检索词，中文原样传，**不要**做额外转义。
- `first`：首次检索为 `true`（页面用来决定是否渲染 facets），翻页时同值即可。
- `pageCount`：页码，从 **1** 开始；`pageSize` 实测 2~20 都正常。
- `locale`：固定 `zh_CN`。

可选检索字段（`ajax_adv_info.php` 的 `searchFieldsList`）：

| code | 含义 | code | 含义 |
| --- | --- | --- | --- |
| `""` | 任意词 | `05` | ISBN |
| `02` | 题名 | `07` | 分类号 |
| `03` | 责任者 | `08` | 索书号 |
| `04` | 主题词 | `09` | 出版社 |
|  |  | `10` | 丛书名 |

排序（`sortsList`）：`relevance` 相关度、`cataDate` 入藏日期、`title` 题名、
`author` 责任者、`callNo` 索书号、`publisher` 出版社、`pubYear` 出版日期；
`sortType` 为 `asc` / `desc`。

`filters` 可传文档类型 / 语种等分面（页面用 `fieldName` + `values`），
`limiter` 用于出版年区间，形式为字符串 `"DT:1900/2026"`。

### 响应

```json
{
  "total": 2781,
  "cost": 0.213,
  "content": [
    {
      "title": "数据结构导论",
      "author": "《数据结构导论》编写组组编",
      "publisher": "哈尔滨工程大学出版社",
      "pubYear": "2018",
      "isbn": "978-7-5661-2011-3",
      "callNo": "TP311.12/503",
      "docTypeName": "中文图书",
      "marcRecNo": "41516a346c5a6a6366623653716834444b2f4e626a513d3d",
      "num": 1
    }
  ]
}
```

- `total`：命中总数（用于算总页数：`ceil(total / pageSize)`）。
- `num`：该书目在本馆的**馆藏复本数**（实测与 `ajax_item.php` 的行数一致）。
- `marcRecNo`：书目记录号，取馆藏时用；**不是** base64 可读串，原样使用。
- 没有结果时 `content` 为 `[]`，`total` 为 0。

## 2. 馆藏（哪个校区、哪个阅览室、能不能借）

```
GET http://202.119.83.14:8080/uopac/opac/ajax_item.php?marc_no=<marcRecNo>
```

⚠️ **`marcRecNo` 原样拼进 query，不要做 URL 编码**：它可能含 `+`，
实测 `marc_no=...2b78...` 能查到，而编码成 `%2B` 反而返回空表。

响应是 **HTML 片段**（不是 JSON）：

```html
<table width="100%" ... id="item">
  <tr class="greytext1">
    <td>索书号</td><td>条码号</td><td>年卷期</td><td>校区—馆藏地</td><td>书刊状态</td>
  </tr>
  <tr class="whitetext">
    <td>TP301.6/214</td><td>1659660</td><td>&nbsp;-</td>
    <td>南京校区—自科短期借阅室（703室）</td><td>可借</td>
  </tr>
  ...
</table>
```

- 每行一条馆藏；`校区—馆藏地` 形如 `南京校区—自科图书阅览室（504室）`、`江阴校区—…`。
- `年卷期` 对图书通常是 `&nbsp;-`，期刊才有值。
- `书刊状态` 实测值：`可借`、`借出`、`阅览`（阅览室不外借）。
- 没有馆藏时返回只有表头的表格。

## 3. 检索字段 / 分面配置

```
POST http://202.119.83.14:8080/uopac/opac/ajax_adv_info.php
```

返回 JSON：`searchFieldsList`、`sortsList`、`sortTypeList`、`docTypeList`、
`langList`、`locationList`（馆藏地）、`deptList`（校区）、`deptLocationList`、
`limitersList`、`locale`。字段会随学校配置变化，界面上的下拉**应当**从这里取，
不要写死。

## 4. 已知限制

- 站点是 `http://`（非 https），且只在内网/校园网可访问；外网访问需要 VPN。
- 接口没有跨域头，**Web 端直接请求会被 CORS 拦**；App 端（io）无此问题。
- 没有官方接口文档，以上全部为实测结论，学校升级 OPAC 时可能失效。
