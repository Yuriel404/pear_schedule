package main

import (
	"embed"
	"encoding/csv"
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"njshare/internal/schedule"
	"njshare/internal/share"
)

//go:embed web/admin.html
var adminAssets embed.FS

const adminCookieName = "njshare_admin"

// sessionStore 保存管理后台的登录会话，只存在内存中，进程重启即失效。
type sessionStore struct {
	mu  sync.Mutex
	ttl time.Duration
	ids map[string]time.Time
}

func newSessionStore(ttl time.Duration) *sessionStore {
	return &sessionStore{ttl: ttl, ids: make(map[string]time.Time)}
}

func (s *sessionStore) create() (string, bool) {
	token, err := share.RandomToken(24)
	if err != nil {
		return "", false
	}
	s.mu.Lock()
	s.ids[token] = time.Now().Add(s.ttl)
	s.mu.Unlock()
	return token, true
}

func (s *sessionStore) valid(token string) bool {
	if token == "" {
		return false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	expiry, ok := s.ids[token]
	if !ok {
		return false
	}
	if time.Now().After(expiry) {
		delete(s.ids, token)
		return false
	}
	return true
}

func (s *sessionStore) remove(token string) {
	s.mu.Lock()
	delete(s.ids, token)
	s.mu.Unlock()
}

func (s *sessionStore) purge() {
	now := time.Now()
	s.mu.Lock()
	for token, expiry := range s.ids {
		if now.After(expiry) {
			delete(s.ids, token)
		}
	}
	s.mu.Unlock()
}

// requestIsHTTPS 判断请求是否来自 HTTPS 客户端或反向代理。
// 生产环境的 TLS 在反向代理终止，因此需要同时检查 X-Forwarded-Proto。
func requestIsHTTPS(r *http.Request) bool {
	if r.TLS != nil {
		return true
	}
	proto := strings.TrimSpace(r.Header.Get("X-Forwarded-Proto"))
	if index := strings.IndexByte(proto, ','); index >= 0 {
		proto = proto[:index]
	}
	return strings.EqualFold(strings.TrimSpace(proto), "https")
}

// requireAdmin 校验管理会话，未登录返回 401。
func (a *application) requireAdmin(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		cookie, err := r.Cookie(adminCookieName)
		if err != nil || !a.sessions.valid(cookie.Value) {
			writeError(w, http.StatusUnauthorized, "unauthorized", "请先登录")
			return
		}
		next(w, r)
	}
}

func (a *application) handleAdminPage(w http.ResponseWriter, r *http.Request) {
	body, err := adminAssets.ReadFile("web/admin.html")
	if err != nil {
		http.Error(w, "管理页面缺失", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	_, _ = w.Write(body)
}

func (a *application) handleAdminLogin(w http.ResponseWriter, r *http.Request) {
	if !a.allowRequest(r, "admin-login", 10) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "登录尝试过于频繁，请稍后再试")
		return
	}
	var request struct {
		Token string `json:"token"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	if a.adminAuth == nil {
		writeError(w, http.StatusInternalServerError, "auth_unavailable", "管理鉴权尚未初始化")
		return
	}
	matched, authErr := a.adminAuth.Verify(request.Token)
	if authErr != nil {
		writeError(w, http.StatusInternalServerError, "auth_failed", "鉴权服务异常")
		return
	}
	if !matched {
		time.Sleep(200 * time.Millisecond)
		writeError(w, http.StatusUnauthorized, "bad_token", "口令不正确")
		return
	}
	session, ok := a.sessions.create()
	if !ok {
		writeError(w, http.StatusInternalServerError, "session_failed", "会话创建失败")
		return
	}
	http.SetCookie(w, &http.Cookie{
		Name:     adminCookieName,
		Value:    session,
		Path:     adminCookiePath(r),
		HttpOnly: true,
		SameSite: http.SameSiteStrictMode,
		Secure:   requestIsHTTPS(r),
		MaxAge:   int((12 * time.Hour).Seconds()),
	})
	a.audit.Append(share.AuditEntry{Action: "admin_login", IP: clientIP(r)})
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (a *application) handleAdminLogout(w http.ResponseWriter, r *http.Request) {
	if cookie, err := r.Cookie(adminCookieName); err == nil {
		a.sessions.remove(cookie.Value)
	}
	http.SetCookie(w, &http.Cookie{
		Name: adminCookieName, Value: "", Path: adminCookiePath(r), MaxAge: -1, HttpOnly: true,
	})
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (a *application) handleAdminOverview(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	writeJSON(w, http.StatusOK, map[string]any{
		"stats":          a.store.Stats(),
		"icsStats":       a.ics.Store().Stats(),
		"roomStats":      a.rooms.Stats(),
		"settings":       settings,
		"actions":        a.audit.Stats(),
		"uptimeSeconds":  int64(time.Since(a.started).Seconds()),
		"wakeupVersion":  a.wakeup.App.VersionName,
		"wakeupPackage":  a.wakeup.App.Package,
		"serverTimeUnix": time.Now().Unix(),
	})
}

func (a *application) handleAdminStats(w http.ResponseWriter, r *http.Request) {
	days, _ := parsePositive(r.URL.Query().Get("days"), 30)
	if days > 366 {
		days = 366
	}
	writeJSON(w, http.StatusOK, a.stats.Trend(days))
}

func (a *application) handleAdminMetrics(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, a.runtimeMetrics())
}

func (a *application) handleAdminShares(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query().Get("q")
	page, _ := strconv.Atoi(r.URL.Query().Get("page"))
	size, _ := strconv.Atoi(r.URL.Query().Get("size"))
	if page < 1 {
		page = 1
	}
	if size < 1 || size > 200 {
		size = 20
	}
	items, total := a.store.List(query, (page-1)*size, size)
	writeJSON(w, http.StatusOK, map[string]any{
		"items": items,
		"total": total,
		"page":  page,
		"size":  size,
	})
}

func (a *application) handleAdminShareDetail(w http.ResponseWriter, r *http.Request) {
	record, err := a.store.Peek(r.PathValue("code"))
	if err != nil {
		writeError(w, http.StatusNotFound, "not_found", "分享码不存在")
		return
	}
	payload := record.Payload
	if record.PayloadKey != "" {
		data, readErr := a.store.ReadPayload(r.Context(), record.PayloadKey)
		if readErr != nil {
			writeError(w, http.StatusInternalServerError, "payload_unavailable", "读取课表正文失败")
			return
		}
		payload = data
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"code":       record.Code,
		"createdAt":  record.CreatedAt,
		"expiresAt":  record.ExpiresAt,
		"owner":      record.Owner,
		"title":      record.Title,
		"source":     record.Source,
		"views":      record.Views,
		"lastViewAt": record.LastViewAt,
		"creatorIp":  record.CreatorIP,
		"userAgent":  record.UserAgent,
		"preview":    share.Preview(payload),
		"payload":    json.RawMessage(payload),
	})
}

func (a *application) handleAdminDeleteShare(w http.ResponseWriter, r *http.Request) {
	code := r.PathValue("code")
	if err := a.store.Delete(code); err != nil {
		writeError(w, http.StatusInternalServerError, "delete_failed", "删除失败")
		return
	}
	a.audit.Append(share.AuditEntry{Action: "admin_delete", Code: code, IP: clientIP(r)})
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (a *application) handleAdminGetSettings(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	writeJSON(w, http.StatusOK, settings)
}

func (a *application) handleAdminPutSettings(w http.ResponseWriter, r *http.Request) {
	var request struct {
		ShareTTLMinutes     *int    `json:"shareTtlMinutes"`
		CreateEnabled       *bool   `json:"createEnabled"`
		WakeupImportEnabled *bool   `json:"wakeupImportEnabled"`
		CreatePerMinute     *int    `json:"createPerMinute"`
		ImportPerMinute     *int    `json:"importPerMinute"`
		MaxCourses          *int    `json:"maxCourses"`
		IcsEnabled          *bool   `json:"icsEnabled"`
		IcsTTLMinutes       *int    `json:"icsTtlMinutes"`
		RoomsEnabled        *bool   `json:"roomsEnabled"`
		RoomTTLMinutes      *int    `json:"roomTtlMinutes"`
		PublicBaseURL       *string `json:"publicBaseUrl"`
		Notice              *string `json:"notice"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	var publicBaseURL string
	if request.PublicBaseURL != nil {
		normalized, err := share.NormalizePublicBaseURL(*request.PublicBaseURL)
		if err != nil {
			writeError(w, http.StatusBadRequest, "invalid_public_base_url", err.Error())
			return
		}
		publicBaseURL = normalized
	}
	err := a.settings.Update(func(s *share.Settings) {
		if request.PublicBaseURL != nil {
			s.PublicBaseURL = publicBaseURL
		}
		if request.ShareTTLMinutes != nil {
			s.ShareTTLMinutes = *request.ShareTTLMinutes
		}
		if request.CreateEnabled != nil {
			s.CreateEnabled = *request.CreateEnabled
		}
		if request.WakeupImportEnabled != nil {
			s.WakeupImportEnabled = *request.WakeupImportEnabled
		}
		if request.CreatePerMinute != nil {
			s.CreatePerMinute = *request.CreatePerMinute
		}
		if request.ImportPerMinute != nil {
			s.ImportPerMinute = *request.ImportPerMinute
		}
		if request.MaxCourses != nil {
			s.MaxCourses = *request.MaxCourses
		}
		if request.IcsEnabled != nil {
			s.IcsEnabled = *request.IcsEnabled
		}
		if request.IcsTTLMinutes != nil {
			s.IcsTTLMinutes = *request.IcsTTLMinutes
		}
		if request.RoomsEnabled != nil {
			s.RoomsEnabled = *request.RoomsEnabled
		}
		if request.RoomTTLMinutes != nil {
			s.RoomTTLMinutes = *request.RoomTTLMinutes
		}
		if request.Notice != nil {
			s.Notice = strings.TrimSpace(*request.Notice)
		}
	})
	if err != nil {
		writeError(w, http.StatusInternalServerError, "save_failed", "保存失败")
		return
	}
	a.audit.Append(share.AuditEntry{Action: "admin_settings", IP: clientIP(r)})
	settings := a.settings.Snapshot()
	writeJSON(w, http.StatusOK, settings)
}

func auditFilterFromRequest(r *http.Request) share.AuditFilter {
	query := r.URL.Query()
	limit, _ := strconv.Atoi(query.Get("limit"))
	if limit < 1 || limit > 1000 {
		limit = 200
	}
	offset, _ := strconv.Atoi(query.Get("offset"))
	if offset < 0 {
		offset = 0
	}
	return share.AuditFilter{
		Action: query.Get("action"),
		Code:   query.Get("code"),
		IP:     query.Get("ip"),
		Query:  query.Get("q"),
		From:   parseUnixTime(query.Get("from")),
		To:     parseUnixTime(query.Get("to")),
		Limit:  limit,
		Offset: offset,
	}
}

func parseUnixTime(text string) int64 {
	value, err := strconv.ParseInt(strings.TrimSpace(text), 10, 64)
	if err != nil || value < 0 {
		return 0
	}
	return value
}

func (a *application) handleAdminAudit(w http.ResponseWriter, r *http.Request) {
	filter := auditFilterFromRequest(r)
	items, total := a.audit.Filter(filter)
	writeJSON(w, http.StatusOK, map[string]any{
		"items":  items,
		"total":  total,
		"limit":  filter.Limit,
		"offset": filter.Offset,
	})
}

// handleAdminAuditExport 按当前筛选条件导出 CSV（不分页）。
func (a *application) handleAdminAuditExport(w http.ResponseWriter, r *http.Request) {
	filter := auditFilterFromRequest(r)
	filter.Limit = 0
	filter.Offset = 0
	items, _ := a.audit.Filter(filter)

	w.Header().Set("Content-Type", "text/csv; charset=utf-8")
	w.Header().Set("Content-Disposition",
		`attachment; filename="audit-`+time.Now().Format("20060102-150405")+`.csv"`)
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte{0xEF, 0xBB, 0xBF})
	writer := csv.NewWriter(w)
	_ = writer.Write([]string{"时间", "动作", "分享码/房间号", "IP", "说明"})
	for _, entry := range items {
		_ = writer.Write([]string{
			time.Unix(entry.Time, 0).Format("2006-01-02 15:04:05"),
			csvSafe(entry.Action),
			csvSafe(entry.Code),
			csvSafe(entry.IP),
			csvSafe(entry.Detail),
		})
	}
	writer.Flush()
}

func csvSafe(value string) string {
	if value == "" {
		return value
	}
	switch value[0] {
	case '=', '+', '-', '@', '\t', '\r':
		return "'" + value
	}
	return value
}

func (a *application) handleAdminImportTest(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Code string `json:"code"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	payload, err := a.importWakeup(request.Code)
	if err != nil {
		writeError(w, http.StatusBadGateway, "import_failed", err.Error())
		return
	}
	summary := struct {
		Title    string            `json:"title"`
		School   string            `json:"school"`
		MaxWeek  int               `json:"maxWeek"`
		Count    int               `json:"count"`
		Warnings []string          `json:"warnings"`
		Courses  []schedule.Course `json:"courses"`
	}{
		Title: payload.Title, School: payload.School, MaxWeek: payload.MaxWeek,
		Count: len(payload.Courses), Warnings: payload.Warnings, Courses: payload.Courses,
	}
	writeJSON(w, http.StatusOK, summary)
}
