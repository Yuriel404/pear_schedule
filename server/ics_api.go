package main

import (
	"errors"
	"net/http"
	"strings"
	"time"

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
// 优先用 PUBLIC_BASE_URL；未配置时按请求推断，反代需要传 X-Forwarded-*。
func (a *application) baseURLOf(r *http.Request) string {
	if a.publicBaseURL != "" {
		return a.publicBaseURL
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
	return scheme + "://" + host
}

func (a *application) handleIcsCreate(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.IcsEnabled {
		writeError(w, http.StatusForbidden, "ics_disabled", "日历链接功能已关闭")
		return
	}
	ip := clientIP(r)
	if !a.limiter.allow("ics:"+ip, settings.CreatePerMinute) {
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
	link, err := a.ics.Create(r.Context(), request.Payload, ics.CreateOptions{
		Owner:   request.Owner,
		TTL:     ttl,
		IP:      ip,
		UA:      r.UserAgent(),
		BaseURL: a.baseURLOf(r),
	})
	if err != nil {
		writeError(w, http.StatusBadRequest, "ics_failed", err.Error())
		return
	}
	a.audit.Append(shareEntry("ics_create", link.Code, ip,
		"事件 "+itoa(link.EventCount)+"，后端 "+link.Backend))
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

// handleIcsFile 提供短链内容，路径形如 /s/<code>.ics。
func (a *application) handleIcsFile(w http.ResponseWriter, r *http.Request) {
	name := r.PathValue("name")
	code := strings.TrimSuffix(name, ".ics")
	if len(code) != 32 || !isHexString(code) {
		writeError(w, http.StatusBadRequest, "bad_code", "链接格式不正确")
		return
	}
	if a.ics.ShouldRedirect() {
		if target := a.ics.PublicURL(code); target != "" {
			http.Redirect(w, r, target, http.StatusFound)
			return
		}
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
	w.Header().Set("Content-Type", "text/calendar; charset=utf-8")
	w.Header().Set("Content-Disposition", `inline; filename="schedule.ics"`)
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
	writeJSON(w, http.StatusOK, map[string]any{
		"config":  a.storage.Masked(),
		"backend": ics.DescribeBackend(a.storage.Snapshot()),
		"detail":  a.ics.BackendName(),
	})
}

func (a *application) handleAdminStoragePut(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Driver           *string `json:"driver"`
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
	candidate := a.storage.Preview(func(config *ics.StorageConfig) {
		if request.Driver != nil {
			config.Driver = *request.Driver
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
	if err := a.storage.Commit(candidate); err != nil {
		writeError(w, http.StatusInternalServerError, "save_failed", "保存失败")
		return
	}
	if err := a.ics.Reload(); err != nil {
		writeError(w, http.StatusInternalServerError, "reload_failed",
			"配置已保存，但切换后端失败："+err.Error())
		return
	}
	a.audit.Append(shareEntry("admin_storage", "", clientIP(r),
		ics.DescribeBackend(a.storage.Snapshot())))
	writeJSON(w, http.StatusOK, map[string]any{
		"config":  a.storage.Masked(),
		"backend": ics.DescribeBackend(a.storage.Snapshot()),
	})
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
