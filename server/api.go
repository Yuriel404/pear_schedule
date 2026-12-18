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

	"njshare/internal/ics"
	"njshare/internal/schedule"
	"njshare/internal/share"
	"njshare/internal/usercenter"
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

const shareClientIDHeader = "X-Client-Id"

// ipRateMultiplier 是粗粒度 IP 兜底上限相对于单客户端限额的倍数。
// 校园出口常有数百名学生共用同一公网 IP，IP 只能作为防刷兜底，
// 不直接充当每个学生的配额。
const ipRateMultiplier = 100

// shareClientID 返回客户端每次启动随机生成的限流标识。
// 它只用于分摊限流计数，不作为身份凭证；格式不合法时按缺失处理。
func shareClientID(r *http.Request) string {
	id := strings.ToLower(strings.TrimSpace(r.Header.Get(shareClientIDHeader)))
	if len(id) != 32 || !isHexString(id) {
		return ""
	}
	return id
}

// allowRequest 先按客户端标识限流，再叠加一层高阈值的 IP 兜底。
// 客户端未携带标识时退回按 IP 限流。
func (a *application) allowRequest(r *http.Request, action string, perMinute int) bool {
	if a.limiter == nil {
		return true
	}
	if perMinute < 1 {
		perMinute = 1
	}
	if identity, ok := usercenter.FromContext(r.Context()); ok && identity.Subject != "" {
		if !a.limiter.allow(action+":user:"+identity.Subject, perMinute) {
			return false
		}
	} else if id := shareClientID(r); id != "" {
		if !a.limiter.allow(action+":client:"+id, perMinute) {
			return false
		}
	} else if !a.limiter.allow(action+":ip:"+clientIP(r), perMinute) {
		return false
	}
	return a.limiter.allow(action+":ip-cap:"+clientIP(r), perMinute*ipRateMultiplier)
}

// count 记录一次按天统计；统计组件缺失时（例如单元测试）静默跳过。
func (a *application) count(metric string, delta int64) {
	if a.stats != nil {
		a.stats.Add(metric, delta)
	}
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
	if !a.allowRequest(r, "create", settings.CreatePerMinute) {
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
	identity := identityOf(r)
	record, err := a.store.CreateAs(request.Payload, ttl, request.Owner, ip, r.UserAgent(),
		identity.Subject, identity.StudentID)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_payload", err.Error())
		return
	}
	a.audit.Append(share.AuditEntry{
		Action: "create", Code: record.Code, IP: ip,
		Detail: "课程 " + itoa(record.CourseCount),
	})
	a.count("shareCreated", 1)
	writeJSON(w, http.StatusOK, map[string]any{
		"code":       record.Code,
		"expiresAt":  record.ExpiresAt,
		"ttlSeconds": int(ttl.Seconds()),
	})
}

// handleShareUploadURL 预分配分享码并签发正文对象的 S3 PUT 地址。
func (a *application) handleShareUploadURL(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.CreateEnabled {
		writeError(w, http.StatusForbidden, "create_disabled", "分享功能已关闭")
		return
	}
	if !a.allowRequest(r, "create", settings.CreatePerMinute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "创建过于频繁，请稍后再试")
		return
	}
	code, err := a.store.AllocateCode()
	if err != nil {
		writeError(w, http.StatusInternalServerError, "allocate_failed", "分配分享码失败")
		return
	}
	uploadURL, fields, err := a.store.PresignPayloadPut(r.Context(), code, 10*time.Minute)
	if err != nil {
		if errors.Is(err, ics.ErrDirectUnsupported) {
			writeError(w, http.StatusBadRequest, "direct_unavailable", "当前未启用 S3 直传")
			return
		}
		writeError(w, http.StatusBadGateway, "presign_failed", "生成上传地址失败")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"code":      code,
		"uploadUrl": uploadURL,
		"method":    "POST",
		"fields":    fields,
		"expiresAt": time.Now().Add(10 * time.Minute).Unix(),
	})
}

// handleCompleteShare 校验客户端直传到 S3 的正文并登记分享码。
func (a *application) handleCompleteShare(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.CreateEnabled {
		writeError(w, http.StatusForbidden, "create_disabled", "分享功能已关闭")
		return
	}
	ip := clientIP(r)
	if !a.allowRequest(r, "share-complete", 30) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "请求过于频繁，请稍后再试")
		return
	}
	code := strings.ToLower(strings.TrimSpace(r.PathValue("code")))
	if len(code) != 32 || !isHexString(code) {
		writeError(w, http.StatusBadRequest, "bad_code", "分享码格式不正确")
		return
	}
	var request createShareRequest
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	if _, err := a.store.Peek(code); err == nil {
		writeError(w, http.StatusConflict, "code_exists", "分享码已存在")
		return
	} else if !errors.Is(err, share.ErrNotFound) {
		writeError(w, http.StatusInternalServerError, "lookup_failed", "读取分享码失败")
		return
	}
	raw, err := a.store.ReadUploadedPayload(r.Context(), code)
	if err != nil {
		writeError(w, http.StatusNotFound, "upload_missing", "上传内容不存在或已过期")
		return
	}
	if len(raw) > share.MaxDirectPayloadBytes {
		_ = a.store.DiscardUploadedPayload(r.Context(), code)
		writeError(w, http.StatusBadRequest, "invalid_payload", "课表内容过大")
		return
	}
	var payload schedule.Payload
	if err := json.Unmarshal(raw, &payload); err != nil {
		_ = a.store.DiscardUploadedPayload(r.Context(), code)
		writeError(w, http.StatusBadRequest, "invalid_payload", "课表内容不是合法 JSON")
		return
	}
	if len(payload.Courses) > settings.MaxCourses {
		_ = a.store.DiscardUploadedPayload(r.Context(), code)
		writeError(w, http.StatusBadRequest, "too_many_courses", "课程条目过多")
		return
	}
	payload.Source = firstNonEmpty(payload.Source, "pear")
	payload.CreatedAt = time.Now().UnixMilli()
	payload.Normalize()
	if err := payload.Validate(); err != nil {
		_ = a.store.DiscardUploadedPayload(r.Context(), code)
		writeError(w, http.StatusBadRequest, "invalid_payload", err.Error())
		return
	}
	ttl := time.Duration(settings.ShareTTLMinutes) * time.Minute
	identity := identityOf(r)
	record, err := a.store.CreateWithPayloadKeyAs(r.Context(), code, &payload, ttl,
		request.Owner, ip, r.UserAgent(), identity.Subject, identity.StudentID)
	if err != nil {
		if errors.Is(err, share.ErrCodeExists) {
			writeError(w, http.StatusConflict, "code_exists", "分享码已存在")
			return
		}
		writeError(w, http.StatusBadGateway, "save_failed", "保存分享失败")
		return
	}
	a.audit.Append(share.AuditEntry{
		Action: "create", Code: record.Code, IP: ip,
		Detail: "课程 " + itoa(record.CourseCount),
	})
	_ = a.store.DiscardUploadedPayload(r.Context(), code)
	a.count("shareCreated", 1)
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
	if !a.allowRequest(r, "get", 60) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "请求过于频繁，请稍后再试")
		return
	}
	record, err := a.store.Get(code)
	if err != nil {
		writeError(w, http.StatusNotFound, "not_found", "分享码不存在或已过期")
		return
	}
	a.audit.Append(share.AuditEntry{Action: "get", Code: record.Code, IP: ip})
	a.count("shareViewed", 1)
	response := map[string]any{
		"code":      record.Code,
		"owner":     record.Owner,
		"title":     record.Title,
		"source":    record.Source,
		"createdAt": record.CreatedAt,
		"expiresAt": record.ExpiresAt,
		"views":     record.Views,
	}
	if record.PayloadKey != "" {
		remaining := time.Until(time.Unix(record.ExpiresAt, 0))
		if remaining > 10*time.Minute {
			remaining = 10 * time.Minute
		}
		if payloadURL, err := a.store.PresignPayloadGet(r.Context(), record.PayloadKey, remaining); err == nil && payloadURL != "" {
			response["payloadUrl"] = payloadURL
			response["payloadExpiresAt"] = time.Now().Add(remaining).Unix()
		} else {
			payload, readErr := a.store.ReadPayload(r.Context(), record.PayloadKey)
			if readErr != nil {
				writeError(w, http.StatusBadGateway, "payload_failed", "读取分享内容失败")
				return
			}
			response["payload"] = json.RawMessage(payload)
		}
	} else {
		response["payload"] = json.RawMessage(record.Payload)
	}
	writeJSON(w, http.StatusOK, response)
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
	if !a.allowRequest(r, "import", settings.ImportPerMinute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "解析过于频繁，请稍后再试")
		return
	}
	var request wakeupImportRequest
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	payload, err := a.importWakeup(request.Code)
	if err != nil {
		a.count("wakeupFailed", 1)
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
	a.count("wakeupImported", 1)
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
