package main

import (
	"crypto/subtle"
	"embed"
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
	var request struct {
		Token string `json:"token"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	expected := a.settings.Snapshot().AdminToken
	if expected == "" || subtle.ConstantTimeCompare([]byte(request.Token), []byte(expected)) != 1 {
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
		Path:     "/admin",
		HttpOnly: true,
		SameSite: http.SameSiteStrictMode,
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
		Name: adminCookieName, Value: "", Path: "/admin", MaxAge: -1, HttpOnly: true,
	})
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (a *application) handleAdminOverview(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	settings.AdminToken = ""
	writeJSON(w, http.StatusOK, map[string]any{
		"stats":          a.store.Stats(),
		"settings":       settings,
		"actions":        a.audit.Stats(),
		"uptimeSeconds":  int64(time.Since(a.started).Seconds()),
		"wakeupVersion":  a.wakeup.App.VersionName,
		"wakeupPackage":  a.wakeup.App.Package,
		"serverTimeUnix": time.Now().Unix(),
	})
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
		"preview":    share.Preview(record.Payload),
		"payload":    json.RawMessage(record.Payload),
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
	settings.AdminToken = ""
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
		Notice              *string `json:"notice"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	err := a.settings.Update(func(s *share.Settings) {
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
	settings.AdminToken = ""
	writeJSON(w, http.StatusOK, settings)
}

func (a *application) handleAdminAudit(w http.ResponseWriter, r *http.Request) {
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	if limit < 1 || limit > 1000 {
		limit = 200
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": a.audit.Tail(limit)})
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
