package main

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"

	"njshare/internal/contentstore"
	"njshare/internal/ics"
	"njshare/internal/schedule"
	"njshare/internal/share"
)

// shareEntry 构造审计记录，避免每处都写一遍结构体字段。
func shareEntry(action, code, ip, detail string) share.AuditEntry {
	return share.AuditEntry{Action: action, Code: code, IP: ip, Detail: detail}
}

type icsCreateRequest struct {
	Owner   string            `json:"owner"`
	Payload *schedule.Payload `json:"payload"`
}

// baseURLOf 决定对外短链的域名。
//
// 优先用后台“运行参数”里的公开访问基址；留空时按请求推断，
// 反代需要传 X-Forwarded-*。该值每次请求实时读取，后台保存后立即生效。
func (a *application) baseURLOf(r *http.Request) string {
	if base := a.settings.Snapshot().PublicBaseURL; base != "" {
		return base
	}
	scheme := "http"
	if r.TLS != nil {
		scheme = "https"
	}
	if forwarded := strings.TrimSpace(r.Header.Get("X-Forwarded-Proto")); forwarded != "" {
		scheme = strings.Split(forwarded, ",")[0]
	}
	host := r.Host
	if forwarded := strings.TrimSpace(r.Header.Get("X-Forwarded-Host")); forwarded != "" {
		host = strings.Split(forwarded, ",")[0]
	}
	return scheme + "://" + host + forwardedPrefix(r)
}

func (a *application) handleIcsCreate(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.IcsEnabled {
		writeError(w, http.StatusForbidden, "ics_disabled", "日历链接功能已关闭")
		return
	}
	ip := clientIP(r)
	if !a.allowRequest(r, "ics", settings.CreatePerMinute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "生成过于频繁，请稍后再试")
		return
	}
	var request icsCreateRequest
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
	request.Payload.Normalize()
	if err := request.Payload.Validate(); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_payload", err.Error())
		return
	}
	if request.Payload.SemesterStart == "" {
		writeError(w, http.StatusBadRequest, "missing_semester_start", "缺少开学日期，无法生成日历")
		return
	}
	ttl := time.Duration(settings.IcsTTLMinutes) * time.Minute
	identity := identityOf(r)
	link, err := a.ics.Create(r.Context(), request.Payload, ics.CreateOptions{
		Owner:     request.Owner,
		TTL:       ttl,
		IP:        ip,
		UA:        r.UserAgent(),
		UserID:    identity.Subject,
		StudentID: identity.StudentID,
		BaseURL:   a.baseURLOf(r),
	})
	if err != nil {
		writeError(w, http.StatusBadRequest, "ics_failed", err.Error())
		return
	}
	a.audit.Append(shareEntry("ics_create", link.Code, ip,
		"事件 "+itoa(link.EventCount)+"，后端 "+link.Backend))
	a.count("icsCreated", 1)
	writeJSON(w, http.StatusOK, map[string]any{
		"code":       link.Code,
		"url":        link.URL,
		"expiresAt":  link.ExpiresAt,
		"ttlSeconds": int(ttl.Seconds()),
		"eventCount": link.EventCount,
		"bytes":      link.Bytes,
		"warnings":   link.Warnings,
	})
}

// handleIcsUploadURL 为客户端本地渲染的 .ics 签发预签名 POST 凭证。
func (a *application) handleIcsUploadURL(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.IcsEnabled {
		writeError(w, http.StatusForbidden, "ics_disabled", "日历链接功能已关闭")
		return
	}
	if !a.allowRequest(r, "ics", settings.CreatePerMinute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "生成过于频繁，请稍后再试")
		return
	}
	code, err := a.ics.AllocateCode()
	if err != nil {
		writeError(w, http.StatusInternalServerError, "allocate_failed", "分配短链码失败")
		return
	}
	uploadURL, fields, err := a.ics.UploadURL(r.Context(), code, 10*time.Minute)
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

// handleIcsComplete 校验客户端直传的 .ics 并登记日历短链。
func (a *application) handleIcsComplete(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.IcsEnabled {
		writeError(w, http.StatusForbidden, "ics_disabled", "日历链接功能已关闭")
		return
	}
	ip := clientIP(r)
	if !a.allowRequest(r, "ics-complete", 30) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "请求过于频繁，请稍后再试")
		return
	}
	code := strings.ToLower(strings.TrimSpace(r.PathValue("code")))
	if len(code) != 32 || !isHexString(code) {
		writeError(w, http.StatusBadRequest, "bad_code", "链接格式不正确")
		return
	}
	var request struct {
		Owner  string `json:"owner"`
		Title  string `json:"title"`
		School string `json:"school"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	ttl := time.Duration(settings.IcsTTLMinutes) * time.Minute
	identity := identityOf(r)
	link, err := a.ics.CompleteUploadAs(r.Context(), code, ttl,
		request.Owner, request.Title, request.School, ip, r.UserAgent(), a.baseURLOf(r),
		identity.Subject, identity.StudentID)
	if err != nil {
		switch {
		case errors.Is(err, ics.ErrNotFound):
			writeError(w, http.StatusNotFound, "upload_missing", "上传内容不存在或已过期")
		case errors.Is(err, ics.ErrInvalidUpload):
			writeError(w, http.StatusBadRequest, "invalid_ics", "上传的日历内容不合法")
		case errors.Is(err, ics.ErrDirectCodeExists):
			writeError(w, http.StatusConflict, "code_exists", "链接已存在")
		default:
			writeError(w, http.StatusBadGateway, "save_failed", "保存日历链接失败")
		}
		return
	}
	a.audit.Append(shareEntry("ics_create", link.Code, ip,
		"事件 "+itoa(link.EventCount)+"，后端 "+link.Backend+"，直传"))
	a.count("icsCreated", 1)
	writeJSON(w, http.StatusOK, map[string]any{
		"code":       link.Code,
		"url":        link.URL,
		"expiresAt":  link.ExpiresAt,
		"ttlSeconds": int(ttl.Seconds()),
		"eventCount": link.EventCount,
		"bytes":      link.Bytes,
		"warnings":   link.Warnings,
		"backend":    link.Backend,
	})
}

// handleIcsFile 提供短链内容，路径形如 /s/<code>.ics。
func (a *application) handleIcsFile(w http.ResponseWriter, r *http.Request) {
	name := r.PathValue("name")
	code := strings.TrimSuffix(name, ".ics")
	if len(code) != 32 || !isHexString(code) {
		writeError(w, http.StatusBadRequest, "bad_code", "链接格式不正确")
		return
	}
	if target, err := a.ics.DirectURL(r.Context(), code); err == nil && target != "" {
		a.count("icsViewed", 1)
		http.Redirect(w, r, target, http.StatusFound)
		return
	}
	data, record, err := a.ics.Read(r.Context(), code)
	if err != nil {
		if errors.Is(err, ics.ErrNotFound) {
			writeError(w, http.StatusNotFound, "not_found", "链接不存在或已过期")
			return
		}
		writeError(w, http.StatusBadGateway, "storage_failed", "存储读取失败")
		return
	}
	a.count("icsViewed", 1)
	w.Header().Set("Content-Type", "text/calendar; charset=utf-8")
	w.Header().Set("Content-Disposition", `attachment; filename="schedule.ics"`)
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Cache-Control", "private, max-age=60")
	w.Header().Set("X-Robots-Tag", "noindex")
	w.Header().Set("X-Ics-Events", itoa(record.EventCount))
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(data)
}

func (a *application) handleAdminIcsList(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query().Get("q")
	page, _ := parsePositive(r.URL.Query().Get("page"), 1)
	size, _ := parsePositive(r.URL.Query().Get("size"), 20)
	if size > 200 {
		size = 200
	}
	items, total := a.ics.Store().List(query, (page-1)*size, size)
	writeJSON(w, http.StatusOK, map[string]any{
		"items":   items,
		"total":   total,
		"page":    page,
		"size":    size,
		"stats":   a.ics.Store().Stats(),
		"backend": a.ics.BackendName(),
	})
}

func (a *application) handleAdminIcsDetail(w http.ResponseWriter, r *http.Request) {
	record, err := a.ics.Store().Peek(r.PathValue("code"))
	if err != nil {
		writeError(w, http.StatusNotFound, "not_found", "短链不存在")
		return
	}
	writeJSON(w, http.StatusOK, record)
}

func (a *application) handleAdminIcsDelete(w http.ResponseWriter, r *http.Request) {
	code := r.PathValue("code")
	if err := a.ics.Delete(r.Context(), code); err != nil {
		writeError(w, http.StatusInternalServerError, "delete_failed", "删除失败："+err.Error())
		return
	}
	a.audit.Append(shareEntry("admin_ics_delete", code, clientIP(r), ""))
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (a *application) handleAdminStorageGet(w http.ResponseWriter, r *http.Request) {
	snapshot := a.storage.Snapshot()
	writeJSON(w, http.StatusOK, map[string]any{
		"config":          a.storage.Masked(),
		"backend":         ics.DescribeBackend(snapshot),
		"detail":          a.ics.BackendName(),
		"contentDriver":   snapshot.ContentDriver,
		"contentBackends": map[string]string{"shares": a.store.BackendName(), "rooms": a.rooms.BackendName()},
		"contentDetail": map[string]string{
			"shares": contentstore.Describe("shares", snapshot),
			"rooms":  contentstore.Describe("rooms", snapshot),
		},
	})
}

func (a *application) handleAdminStoragePut(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Driver           *string `json:"driver"`
		ContentDriver    *string `json:"contentDriver"`
		LocalDir         *string `json:"localDir"`
		S3Endpoint       *string `json:"s3Endpoint"`
		S3Region         *string `json:"s3Region"`
		S3Bucket         *string `json:"s3Bucket"`
		S3AccessKey      *string `json:"s3AccessKey"`
		S3SecretKey      *string `json:"s3SecretKey"`
		S3PathPrefix     *string `json:"s3PathPrefix"`
		S3PublicBaseURL  *string `json:"s3PublicBaseUrl"`
		S3ForcePathStyle *bool   `json:"s3ForcePathStyle"`
		S3Redirect       *bool   `json:"s3Redirect"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	previous := a.storage.Snapshot()
	candidate := a.storage.Preview(func(config *ics.StorageConfig) {
		if request.Driver != nil {
			config.Driver = *request.Driver
		}
		if request.ContentDriver != nil {
			config.ContentDriver = *request.ContentDriver
		}
		if request.LocalDir != nil {
			config.LocalDir = *request.LocalDir
		}
		if request.S3Endpoint != nil {
			config.S3Endpoint = *request.S3Endpoint
		}
		if request.S3Region != nil {
			config.S3Region = *request.S3Region
		}
		if request.S3Bucket != nil {
			config.S3Bucket = *request.S3Bucket
		}
		if request.S3AccessKey != nil {
			config.S3AccessKey = *request.S3AccessKey
		}
		if request.S3SecretKey != nil {
			config.S3SecretKey = *request.S3SecretKey
		}
		if request.S3PathPrefix != nil {
			config.S3PathPrefix = *request.S3PathPrefix
		}
		if request.S3PublicBaseURL != nil {
			config.S3PublicBaseURL = *request.S3PublicBaseURL
		}
		if request.S3ForcePathStyle != nil {
			config.S3ForcePathStyle = *request.S3ForcePathStyle
		}
		if request.S3Redirect != nil {
			config.S3Redirect = *request.S3Redirect
		}
	})
	// 先试构造后端：配置不可用时直接拒绝，不写入磁盘。
	if _, err := ics.NewBackend(candidate, a.dataDir); err != nil {
		writeError(w, http.StatusBadRequest, "backend_failed", err.Error())
		return
	}
	contentChanged := contentStorageChanged(previous, candidate)
	var shareBackend, roomBackend contentstore.Backend
	if contentChanged {
		ctx, cancel := context.WithTimeout(r.Context(), 30*time.Second)
		defer cancel()
		var err error
		if shareBackend, err = contentstore.New("shares", candidate, a.dataDir); err == nil {
			err = contentstore.Probe(ctx, shareBackend)
		}
		if err == nil {
			roomBackend, err = contentstore.New("rooms", candidate, a.dataDir)
		}
		if err == nil {
			err = contentstore.Probe(ctx, roomBackend)
		}
		if err != nil {
			writeError(w, http.StatusBadRequest, "content_backend_failed", err.Error())
			return
		}
	}
	if err := a.storage.Commit(candidate); err != nil {
		writeError(w, http.StatusInternalServerError, "save_failed", "保存失败")
		return
	}
	if err := a.ics.Reload(); err != nil {
		writeError(w, http.StatusInternalServerError, "reload_failed",
			"配置已保存，但切换后端失败："+err.Error())
		return
	}
	if contentChanged {
		ctx, cancel := context.WithTimeout(r.Context(), 60*time.Second)
		defer cancel()
		if err := a.store.SwitchBackend(ctx, shareBackend); err != nil {
			writeError(w, http.StatusInternalServerError, "content_migrate_failed",
				"配置已保存，但迁移分享内容失败："+err.Error())
			return
		}
		if err := a.rooms.SwitchBackend(ctx, roomBackend); err != nil {
			writeError(w, http.StatusInternalServerError, "content_migrate_failed",
				"配置已保存，但迁移房间内容失败："+err.Error())
			return
		}
	}
	detail := ics.DescribeBackend(a.storage.Snapshot())
	if contentChanged {
		detail += "；内容 " + candidate.ContentDriver
	}
	a.audit.Append(shareEntry("admin_storage", "", clientIP(r), detail))
	writeJSON(w, http.StatusOK, map[string]any{
		"config":          a.storage.Masked(),
		"backend":         ics.DescribeBackend(a.storage.Snapshot()),
		"contentBackends": map[string]string{"shares": a.store.BackendName(), "rooms": a.rooms.BackendName()},
		"contentDetail": map[string]string{
			"shares": contentstore.Describe("shares", a.storage.Snapshot()),
			"rooms":  contentstore.Describe("rooms", a.storage.Snapshot()),
		},
	})
}

// contentStorageChanged 判断分享码与房间内容存储是否需要迁移。
func contentStorageChanged(previous, next ics.StorageConfig) bool {
	if previous.ContentDriver != next.ContentDriver {
		return true
	}
	if next.ContentDriver != "s3" {
		return false
	}
	return previous.S3Endpoint != next.S3Endpoint ||
		previous.S3Region != next.S3Region ||
		previous.S3Bucket != next.S3Bucket ||
		previous.S3AccessKey != next.S3AccessKey ||
		previous.S3SecretKey != next.S3SecretKey ||
		previous.S3PathPrefix != next.S3PathPrefix ||
		previous.S3ForcePathStyle != next.S3ForcePathStyle
}

func parsePositive(text string, fallback int) (int, bool) {
	if text == "" {
		return fallback, false
	}
	value := 0
	for index := 0; index < len(text); index++ {
		if text[index] < '0' || text[index] > '9' {
			return fallback, false
		}
		value = value*10 + int(text[index]-'0')
	}
	if value < 1 {
		return fallback, false
	}
	return value, true
}
