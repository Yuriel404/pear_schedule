package main

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"net"
	"net/http"
	"strconv"
	"strings"
	"time"

	"njshare/internal/schedule"
	"njshare/internal/share"
	"njshare/internal/wakeup"
)

const maxBodyBytes = 1 << 20

type errorBody struct {
	Error struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(value); err != nil {
		log.Printf("写响应失败：%v", err)
	}
}

func writeError(w http.ResponseWriter, status int, code, message string) {
	var body errorBody
	body.Error.Code = code
	body.Error.Message = message
	writeJSON(w, status, body)
}

func readJSON(w http.ResponseWriter, r *http.Request, target any) error {
	decoder := json.NewDecoder(io.LimitReader(r.Body, maxBodyBytes))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(target); err != nil {
		writeError(w, http.StatusBadRequest, "bad_json", "请求体不是合法 JSON")
		return err
	}
	return nil
}

func clientIP(r *http.Request) string {
	if forwarded := r.Header.Get("X-Forwarded-For"); forwarded != "" {
		parts := strings.Split(forwarded, ",")
		if ip := strings.TrimSpace(parts[0]); ip != "" {
			return ip
		}
	}
	if realIP := strings.TrimSpace(r.Header.Get("X-Real-IP")); realIP != "" {
		return realIP
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

func (a *application) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"uptime":  int64(time.Since(a.started).Seconds()),
		"version": "1.0.0",
	})
}

func (a *application) handlePublicConfig(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	writeJSON(w, http.StatusOK, map[string]any{
		"ttlMinutes":          settings.ShareTTLMinutes,
		"createEnabled":       settings.CreateEnabled,
		"wakeupImportEnabled": settings.WakeupImportEnabled,
		"icsEnabled":          settings.IcsEnabled,
		"icsTtlMinutes":       settings.IcsTTLMinutes,
		"roomsEnabled":        settings.RoomsEnabled,
		"roomTtlMinutes":      settings.RoomTTLMinutes,
		"notice":              settings.Notice,
	})
}

type createShareRequest struct {
	Owner   string            `json:"owner"`
	Payload *schedule.Payload `json:"payload"`
}

func (a *application) handleCreateShare(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.CreateEnabled {
		writeError(w, http.StatusForbidden, "create_disabled", "分享功能已关闭")
		return
	}
	ip := clientIP(r)
	if !a.limiter.allow("create:"+ip, settings.CreatePerMinute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "创建过于频繁，请稍后再试")
		return
	}
	var request createShareRequest
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	if request.Payload == nil {
		writeError(w, http.StatusBadRequest, "empty_payload", "缺少课表内容")
		return
	}
	if len(request.Payload.Courses) > settings.MaxCourses {
		writeError(w, http.StatusBadRequest, "too_many_courses", "课程条目过多")
		return
	}
	request.Payload.Source = firstNonEmpty(request.Payload.Source, "pear")
	request.Payload.CreatedAt = time.Now().UnixMilli()

	ttl := time.Duration(settings.ShareTTLMinutes) * time.Minute
	record, err := a.store.Create(request.Payload, ttl, request.Owner, ip, r.UserAgent())
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_payload", err.Error())
		return
	}
	a.audit.Append(share.AuditEntry{
		Action: "create", Code: record.Code, IP: ip,
		Detail: "课程 " + itoa(record.CourseCount),
	})
	writeJSON(w, http.StatusOK, map[string]any{
		"code":       record.Code,
		"expiresAt":  record.ExpiresAt,
		"ttlSeconds": int(ttl.Seconds()),
	})
}

func (a *application) handleGetShare(w http.ResponseWriter, r *http.Request) {
	code := r.PathValue("code")
	if len(code) != 32 {
		writeError(w, http.StatusBadRequest, "bad_code", "分享码格式不正确")
		return
	}
	ip := clientIP(r)
	if !a.limiter.allow("get:"+ip, 60) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "请求过于频繁，请稍后再试")
		return
	}
	record, err := a.store.Get(code)
	if err != nil {
		writeError(w, http.StatusNotFound, "not_found", "分享码不存在或已过期")
		return
	}
	a.audit.Append(share.AuditEntry{Action: "get", Code: record.Code, IP: ip})
	writeJSON(w, http.StatusOK, map[string]any{
		"code":      record.Code,
		"owner":     record.Owner,
		"title":     record.Title,
		"source":    record.Source,
		"createdAt": record.CreatedAt,
		"expiresAt": record.ExpiresAt,
		"views":     record.Views,
		"payload":   json.RawMessage(record.Payload),
	})
}

type wakeupImportRequest struct {
	Code string `json:"code"`
}

type wakeupImportResponse struct {
	Source   string            `json:"source"`
	Payload  *schedule.Payload `json:"payload"`
	Warnings []string          `json:"warnings,omitempty"`
}

func (a *application) handleWakeupImport(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.WakeupImportEnabled {
		writeError(w, http.StatusForbidden, "import_disabled", "WakeUp 口令解析已关闭")
		return
	}
	ip := clientIP(r)
	if !a.limiter.allow("import:"+ip, settings.ImportPerMinute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "解析过于频繁，请稍后再试")
		return
	}
	var request wakeupImportRequest
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	payload, err := a.importWakeup(request.Code)
	if err != nil {
		a.audit.Append(share.AuditEntry{Action: "wakeup_import_failed", IP: ip, Detail: err.Error()})
		switch {
		case errors.Is(err, wakeup.ErrCodeExpired):
			writeError(w, http.StatusGone, "code_expired", "口令已失效，请让对方重新分享")
		case errors.Is(err, errBadWakeupCode):
			writeError(w, http.StatusBadRequest, "bad_code", "口令格式不正确")
		default:
			writeError(w, http.StatusBadGateway, "upstream_failed", "解析失败，请稍后重试")
		}
		return
	}
	a.audit.Append(share.AuditEntry{
		Action: "wakeup_import", IP: ip,
		Detail: "课程 " + itoa(len(payload.Courses)),
	})
	writeJSON(w, http.StatusOK, wakeupImportResponse{
		Source:   "wakeup",
		Payload:  payload,
		Warnings: payload.Warnings,
	})
}

var errBadWakeupCode = errors.New("bad wakeup code")

func (a *application) importWakeup(code string) (*schedule.Payload, error) {
	code = strings.ToLower(strings.TrimSpace(code))
	if len(code) != 32 || !isHexString(code) {
		return nil, errBadWakeupCode
	}
	if !a.inflight.tryStart(code) {
		return nil, errors.New("wakeup: 同一口令正在解析中，请稍后再试")
	}
	defer a.inflight.done(code)

	text, err := a.wakeup.Import(code)
	if err != nil {
		return nil, err
	}
	parsed, err := wakeup.ParseShareData(text)
	if err != nil {
		return nil, err
	}
	return parsed.ToPayload()
}

func isHexString(text string) bool {
	for i := 0; i < len(text); i++ {
		c := text[i]
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}

func itoa(value int) string {
	return strconv.Itoa(value)
}

func firstNonEmpty(values ...string) string {
	for _, value := range values {
		if strings.TrimSpace(value) != "" {
			return value
		}
	}
	return ""
}
