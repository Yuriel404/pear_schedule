package campus

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"strings"
	"time"
)

// yffTimeout 是江阴电费接口的单次请求超时。接口正常在 1 秒内返回，
// 15 秒足够覆盖校园网慢速场景，又不会让 CLI 长时间挂住。
const yffTimeout = 15 * time.Second

// 江阴电费接口的错误分类：调用方据此决定「改房号 / 重新登录 / 稍后重试」。
// 都是普通 error，可用 errors.Is 判断。
var (
	// ErrRoomNotFound 表示服务端没有这间宿舍：房号输错，或房间已注销。
	ErrRoomNotFound = errors.New("没有找到这间宿舍，请核对楼栋号和宿舍号")
	// ErrUnauthorized 表示令牌失效（HTTP 401），可用房号静默重登。
	ErrUnauthorized = errors.New("宿舍号登录已失效，请重新登录")
)

// DormEnergy 是江阴校区一间宿舍的电费概况，对应 GetHomeData 的 roomList[0]。
type DormEnergy struct {
	// RoomNo 是服务端给的展示房号，如「10-103」。
	RoomNo string `json:"roomNo"`
	// Balance 是可用余额，单位元。
	Balance float64 `json:"balance"`
	// YesterdayUse 是昨日用电量，单位度（kWh）。
	YesterdayUse float64 `json:"yesterdayUse"`
	// Status 是原站状态码：实测 0 为正常，（余额不足等其它取值由原站定义）。
	Status int `json:"status"`
	// StatusName 是电表状态文案，如「正常」「余额不足」，**由原站给出**。
	StatusName string `json:"statusName"`
	// MeterSN 是电表编号。
	MeterSN string `json:"meterSN"`
	// Online 表示电表是否在线。
	Online bool `json:"online"`
	// OwnerDtsID 是房间明细主键，查用能时使用。
	OwnerDtsID string `json:"ownerDtsId"`
}

// EnergyPoint 是一个用能数据点。
//
// Time 在日曲线中是两位日期（01 至当月天数），在月曲线中是两位月份。
type EnergyPoint struct {
	Time     string  `json:"time"`
	PowerUse float64 `json:"powerUse"`
}

// YFFService 是江阴校区宿舍电费（yff.njust.edu.cn）的只读客户端。
//
// 只发查询类请求：登录、查账户/房间、查用能。不下单、不上传、不改密。
type YFFService struct {
	// HTTP 可注入自定义客户端；为零值时使用 http.DefaultClient。
	HTTP *http.Client
	// BaseURL 是接口基地址，末尾有无 `/` 都可以；为空时用默认地址。
	BaseURL string
}

// NewYFFService 创建默认配置的江阴电费客户端（15 秒超时）。
func NewYFFService() *YFFService {
	return &YFFService{
		HTTP:    &http.Client{Timeout: yffTimeout},
		BaseURL: DefaultYFFBaseURL,
	}
}

// baseURL 返回去掉末尾 `/` 的基地址；空值回退到默认地址。
func (s *YFFService) baseURL() string {
	base := strings.TrimSpace(s.BaseURL)
	if base == "" {
		base = DefaultYFFBaseURL
	}
	return strings.TrimRight(base, "/")
}

// httpClient 返回注入的客户端，未注入时用默认客户端。
func (s *YFFService) httpClient() *http.Client {
	if s.HTTP != nil {
		return s.HTTP
	}
	return http.DefaultClient
}

// do 发送请求并读回响应体。请求头按前端资源还原：JSON Content-Type、
// Origin/Referer 指向站点自身、桌面 Chrome UA；token 非空时带 Bearer 头。
//
// 除注入客户端的超时外，这里再用 context 兜一层 15 秒上限，避免调用方
// 传入没有 deadline 的 context 时无限等待。
func (s *YFFService) do(ctx context.Context, method, path string, payload any, token string) (int, []byte, error) {
	base := s.baseURL()
	var body io.Reader
	if payload != nil {
		raw, err := json.Marshal(payload)
		if err != nil {
			return 0, nil, fmt.Errorf("构造江阴电费请求失败：%w", err)
		}
		body = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(ctx, method, base+path, body)
	if err != nil {
		return 0, nil, fmt.Errorf("构造江阴电费请求失败：%w", err)
	}
	req.Header.Set("Content-Type", "application/json;charset=UTF-8")
	req.Header.Set("Accept", "application/json, text/plain, */*")
	req.Header.Set("Origin", base)
	req.Header.Set("Referer", base+"/")
	req.Header.Set("User-Agent", desktopChromeUA)
	if token = strings.TrimSpace(token); token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}

	requestCtx, cancel := context.WithTimeout(ctx, yffTimeout)
	defer cancel()
	resp, err := s.httpClient().Do(req.WithContext(requestCtx))
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) {
			return 0, nil, errors.New("访问江阴电费系统超时，请稍后重试")
		}
		return 0, nil, fmt.Errorf("访问江阴电费系统失败：%w", err)
	}
	defer resp.Body.Close() //nolint:errcheck // 只读响应，关闭错误无意义
	data, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil {
		return resp.StatusCode, nil, fmt.Errorf("读取江阴电费响应失败：%w", err)
	}
	return resp.StatusCode, data, nil
}

// Login 用宿舍号换令牌。
//
// 认证只凭宿舍号、没有密码；成功返回的 JWT 有效期 7 天。房号不存在时
// 服务端返回 HTTP 400 + 纯文本「未查询到宿舍」，这里映射成 ErrRoomNotFound。
func (s *YFFService) Login(ctx context.Context, roomNo string) (string, error) {
	roomNo = strings.TrimSpace(roomNo)
	if roomNo == "" {
		return "", errors.New("宿舍号不能为空")
	}
	status, body, err := s.do(ctx, http.MethodPost, "/api/Main/Login", yffLoginRequest{
		IP:       s.baseURL(),
		UserName: roomNo,
	}, "")
	if err != nil {
		return "", err
	}
	switch {
	case status == http.StatusUnauthorized:
		return "", ErrUnauthorized
	case status == http.StatusBadRequest:
		// 400 有两种：纯文本「未查询到宿舍」= 房号不存在；其余视为格式问题。
		if strings.Contains(string(body), "未查询到宿舍") {
			return "", ErrRoomNotFound
		}
		return "", errors.New("宿舍号格式不对，请按提示重新填写")
	case status != http.StatusOK:
		return "", fmt.Errorf("登录江阴电费失败（HTTP %d）%s", status, yffErrorSuffix(body))
	}
	var decoded struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(body, &decoded); err != nil {
		return "", fmt.Errorf("登录江阴电费失败：响应解析失败（%w）", err)
	}
	token := strings.TrimSpace(decoded.Token)
	if token == "" {
		return "", errors.New("登录江阴电费失败：服务端没有返回令牌")
	}
	return token, nil
}

// Home 查询账户下第一间宿舍的电费概况：余额、昨日用电、表状态。
//
// 注意：服务端不返回抄表时间，这是「本次读取时刻」的实时值；余额会随用电
// 实时变动，不宜高频轮询。roomList 为空时返回 error。
func (s *YFFService) Home(ctx context.Context, token string) (*DormEnergy, error) {
	token = strings.TrimSpace(token)
	if token == "" {
		return nil, ErrUnauthorized
	}
	home, err := s.fetchHome(ctx, token)
	if err != nil {
		return nil, err
	}
	if len(home.RoomList) == 0 {
		return nil, errors.New("没有查询到宿舍电费信息：服务端没有返回房间列表")
	}
	room := home.RoomList[0]
	if strings.TrimSpace(room.RoomNo) == "" && strings.TrimSpace(room.OwnerDtsID) == "" {
		return nil, errors.New("没有查询到宿舍电费信息：服务端返回的房间数据为空")
	}
	energy := room.toDormEnergy()
	return &energy, nil
}

// Energy 查询用能曲线：kind=1 为日曲线（month 形如 2026-11），kind=2 为
// 月曲线（month 形如 2026，月曲线按整年返回）。
//
// roomNo 可以是 Home 返回的 OwnerDtsID（长数字主键，直接使用、不再多发请求），
// 也可以是登录/展示房号（如 10103、10-103），后者会先查一次 GetHomeData
// 解析出房间主键；为空时取房间列表第一间。
//
// 第二个返回值是服务端 totalPower 四舍五入后的整数（单位 kWh，空列表时为 0）；
// 需要精确值时累加 EnergyPoint.PowerUse。energyList 为空是合法结果（未来月份、
// 开户前、日用能只保留约 3 个月都会这样）。
func (s *YFFService) Energy(ctx context.Context, token, roomNo, month string, kind int) ([]EnergyPoint, int, error) {
	token = strings.TrimSpace(token)
	if token == "" {
		return nil, 0, ErrUnauthorized
	}
	if kind != 1 && kind != 2 {
		return nil, 0, fmt.Errorf("用能类型必须是 1（日）或 2（月），收到 %d", kind)
	}
	month = strings.TrimSpace(month)
	if month == "" {
		return nil, 0, errors.New("用能日期不能为空")
	}
	ownerDtsID, err := s.resolveOwnerDtsID(ctx, token, roomNo)
	if err != nil {
		return nil, 0, err
	}
	status, body, err := s.do(ctx, http.MethodPost, "/api/Main/GetEnergyData", yffEnergyRequest{
		IP:         s.baseURL(),
		Type:       kind,
		EnergyDate: normalizeEnergyDate(month, kind),
		OwnerDtsID: ownerDtsID,
	}, token)
	if err != nil {
		return nil, 0, err
	}
	switch {
	case status == http.StatusUnauthorized:
		return nil, 0, ErrUnauthorized
	case status == http.StatusBadRequest:
		return nil, 0, fmt.Errorf("查询用电数据失败（HTTP 400）%s", yffErrorSuffix(body))
	case status != http.StatusOK:
		return nil, 0, fmt.Errorf("查询用电数据失败（HTTP %d）%s", status, yffErrorSuffix(body))
	}
	var decoded yffEnergyData
	if err := json.Unmarshal(body, &decoded); err != nil {
		return nil, 0, fmt.Errorf("查询用电数据失败：响应解析失败（%w）", err)
	}
	points := make([]EnergyPoint, 0, len(decoded.EnergyList))
	sum := 0.0
	for _, item := range decoded.EnergyList {
		label := strings.TrimSpace(item.Time)
		if label == "" {
			continue
		}
		points = append(points, EnergyPoint{Time: label, PowerUse: item.PowerUse})
		sum += item.PowerUse
	}
	total := decoded.TotalPower
	if total == 0 && len(points) > 0 {
		// totalPower 缺失时用逐项和兜底，避免「有曲线但合计 0 度」。
		total = sum
	}
	return points, int(math.Round(total)), nil
}

// fetchHome 拉取 GetHomeData 原始响应（含全部房间），供 Home 与 Energy 共用。
func (s *YFFService) fetchHome(ctx context.Context, token string) (*yffHomeData, error) {
	query := url.Values{"ip": []string{s.baseURL()}}.Encode()
	status, body, err := s.do(ctx, http.MethodGet, "/api/Main/GetHomeData?"+query, nil, token)
	if err != nil {
		return nil, err
	}
	switch {
	case status == http.StatusUnauthorized:
		return nil, ErrUnauthorized
	case status == http.StatusBadRequest:
		return nil, fmt.Errorf("查询宿舍电费失败（HTTP 400）%s", yffErrorSuffix(body))
	case status != http.StatusOK:
		return nil, fmt.Errorf("查询宿舍电费失败（HTTP %d）%s", status, yffErrorSuffix(body))
	}
	var decoded yffHomeData
	if err := json.Unmarshal(body, &decoded); err != nil {
		return nil, fmt.Errorf("查询宿舍电费失败：响应解析失败（%w）", err)
	}
	return &decoded, nil
}

// resolveOwnerDtsID 把调用方给的房号解析成 GetEnergyData 需要的房间主键。
func (s *YFFService) resolveOwnerDtsID(ctx context.Context, token, roomNo string) (string, error) {
	roomNo = strings.TrimSpace(roomNo)
	if isYFFRoomID(roomNo) {
		// 已经是服务端房间主键（Home 的 ownerDtsId），直接使用。
		return roomNo, nil
	}
	home, err := s.fetchHome(ctx, token)
	if err != nil {
		return "", err
	}
	if len(home.RoomList) == 0 {
		return "", errors.New("没有查询到宿舍电费信息：服务端没有返回房间列表")
	}
	if roomNo == "" {
		return yffRoomID(home.RoomList[0])
	}
	for _, room := range home.RoomList {
		if matchYFFRoom(room, roomNo) {
			return yffRoomID(room)
		}
	}
	return "", fmt.Errorf("没有找到宿舍 %s 的用电信息", roomNo)
}

// yffRoomID 取房间主键，主键缺失时给出可读错误。
func yffRoomID(room yffRoom) (string, error) {
	id := strings.TrimSpace(room.OwnerDtsID)
	if id == "" {
		return "", errors.New("用电数据缺少房间主键，请稍后重试")
	}
	return id, nil
}

// matchYFFRoom 判断房号是否指向该房间。
//
// 登录房号是纯数字（10103），展示房号带分隔（10-103），教师/青年公寓带楼栋名，
// 所以依次按原文、房间主键、纯数字归一三种方式比较。
func matchYFFRoom(room yffRoom, want string) bool {
	display := strings.TrimSpace(room.RoomNo)
	if display == "" {
		return false
	}
	if strings.EqualFold(display, want) || strings.TrimSpace(room.OwnerDtsID) == want {
		return true
	}
	displayDigits := digitsOnly(display)
	return displayDigits != "" && displayDigits == digitsOnly(want)
}

// isYFFRoomID 判断一个字符串是否像服务端房间主键：全数字且明显长于房号。
//
// 学生宿舍登录房号是 5 位数字，教师/青年公寓含文字，只有 ownerDtsId 是
// 十几位以上的长数字串。
func isYFFRoomID(value string) bool {
	if len(value) < 12 {
		return false
	}
	for _, r := range value {
		if r < '0' || r > '9' {
			return false
		}
	}
	return true
}

// digitsOnly 只保留 ASCII 数字。
func digitsOnly(value string) string {
	var builder strings.Builder
	for _, r := range value {
		if r >= '0' && r <= '9' {
			builder.WriteRune(r)
		}
	}
	return builder.String()
}

// normalizeEnergyDate 把调用方给的日期归一成接口要求的形态。
//
// 日曲线只认 yyyy-MM：传 yyyy-MM-dd 时服务端按日期解析并**排除该日**，
// 所以多出来的「日」必须截掉；月曲线只认 yyyy，传 yyyy-MM 会被当成非法日期。
func normalizeEnergyDate(month string, kind int) string {
	if kind == 2 {
		if len(month) >= 4 && isDigits(month[:4]) {
			return month[:4]
		}
		return month
	}
	if len(month) >= 7 && isDigits(month[:4]) && month[4] == '-' && isDigits(month[5:7]) {
		return month[:7]
	}
	return month
}

// isDigits 判断字符串是否全为 ASCII 数字（空串返回 false）。
func isDigits(value string) bool {
	if value == "" {
		return false
	}
	for _, r := range value {
		if r < '0' || r > '9' {
			return false
		}
	}
	return true
}

// yffErrorSuffix 从错误响应里取一段可读文案，拼在错误信息后面。
//
// 400 可能是纯文本（「未查询到宿舍」）也可能是 problem+json，两种都兼容；
// 取不到时返回空串，不产生「：」这样的尾巴。
func yffErrorSuffix(body []byte) string {
	message := yffResponseMessage(body)
	if message == "" {
		return ""
	}
	return "：" + message
}

// yffResponseMessage 把错误响应体压成一行短文。
func yffResponseMessage(body []byte) string {
	text := strings.TrimSpace(string(body))
	if text == "" {
		return ""
	}
	var problem struct {
		Title  string `json:"title"`
		Detail string `json:"detail"`
	}
	if json.Unmarshal(body, &problem) == nil {
		var parts []string
		for _, part := range []string{problem.Title, problem.Detail} {
			if part = strings.TrimSpace(part); part != "" {
				parts = append(parts, part)
			}
		}
		if len(parts) > 0 {
			text = strings.Join(parts, "：")
		}
	}
	text = strings.Join(strings.Fields(text), " ")
	runes := []rune(text)
	if len(runes) > 100 {
		text = string(runes[:100]) + "…"
	}
	return text
}

// yffLoginRequest 是 /api/Main/Login 的请求体。
type yffLoginRequest struct {
	IP       string `json:"ip"`
	UserName string `json:"userName"`
}

// yffEnergyRequest 是 /api/Main/GetEnergyData 的请求体。
type yffEnergyRequest struct {
	IP         string `json:"ip"`
	Type       int    `json:"type"`
	EnergyDate string `json:"energyDate"`
	OwnerDtsID string `json:"ownerDtsId"`
}

// yffHomeData 是 /api/Main/GetHomeData 的响应。
type yffHomeData struct {
	OwnerID  string    `json:"ownerId"`
	UserNo   string    `json:"userNo"`
	UserName string    `json:"userName"`
	RoomList []yffRoom `json:"roomList"`
}

// yffRoom 是 GetHomeData 响应里的一间房。
type yffRoom struct {
	OwnerDtsID string `json:"ownerDtsId"`
	RoomNo     string `json:"roomNo"`
	MeterType  int    `json:"meterType"`
	MeterSN    string `json:"meterSN"`
	Status     int    `json:"status"`
	StatusName string `json:"statusName"`
	// YesterdayUse 对应服务端字段 `yestodayPowerUse`（原文拼写如此，不能改）。
	YesterdayUse float64 `json:"yestodayPowerUse"`
	OpenOrClose  string  `json:"openOrClose"`
	Balance      float64 `json:"balance"`
	Online       bool    `json:"online"`
}

// toDormEnergy 把房间数据转成对外模型。
func (r yffRoom) toDormEnergy() DormEnergy {
	return DormEnergy{
		RoomNo:       strings.TrimSpace(r.RoomNo),
		Balance:      r.Balance,
		YesterdayUse: r.YesterdayUse,
		Status:       r.Status,
		StatusName:   strings.TrimSpace(r.StatusName),
		MeterSN:      strings.TrimSpace(r.MeterSN),
		Online:       r.Online,
		OwnerDtsID:   strings.TrimSpace(r.OwnerDtsID),
	}
}

// yffEnergyData 是 /api/Main/GetEnergyData 的响应。
type yffEnergyData struct {
	RoomNo     string  `json:"roomNo"`
	EnergyDate string  `json:"energyDate"`
	TotalPower float64 `json:"totalPower"`
	EnergyList []struct {
		Time     string  `json:"time"`
		PowerUse float64 `json:"powerUse"`
	} `json:"energyList"`
}
