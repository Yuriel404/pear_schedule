package ics

import (
	"bytes"
	"context"
	"errors"
	"strings"
	"time"
)

// 直传日历的存储约束。
const (
	MaxUploadBytes      = 4 << 20
	CalendarContentType = "text/calendar; charset=utf-8"
	calendarDisposition = `attachment; filename="schedule.ics"`
)

var (
	// ErrDirectCodeExists 表示直传使用的短链码已经登记。
	ErrDirectCodeExists = errors.New("ics: code already exists")
	// ErrInvalidUpload 表示直传的 .ics 内容不合法。
	ErrInvalidUpload = errors.New("ics: uploaded content is not a valid calendar")
)

// AllocateCode 为客户端直传预分配一个尚未登记的短链码。
func (s *Service) AllocateCode() (string, error) {
	for attempt := 0; attempt < 20; attempt++ {
		code, err := newCode()
		if err != nil {
			return "", err
		}
		if _, err := s.store.Peek(code); errors.Is(err, ErrNotFound) {
			return code, nil
		}
	}
	return "", errors.New("ics: 短链码分配失败")
}

// UploadURL 返回客户端直传 .ics 的临时对象预签名 POST 凭证。
func (s *Service) UploadURL(ctx context.Context, code string, expires time.Duration) (string, map[string]string, error) {
	return s.currentBackend().PresignedPost(ctx, "uploads/"+code+".ics",
		CalendarContentType, MaxUploadBytes, expires)
}

// validateUploadedICS 校验客户端直传的日历只包含受控的文本日历结构。
// 返回 VEVENT 数量；ATTACH 等附件属性与 NUL 字节会被拒绝。
func validateUploadedICS(data []byte) (int, error) {
	trimmed := bytes.TrimRight(data, " \t\r\n")
	if !bytes.HasPrefix(trimmed, []byte("BEGIN:VCALENDAR")) ||
		!bytes.HasSuffix(trimmed, []byte("END:VCALENDAR")) {
		return 0, ErrInvalidUpload
	}
	for _, line := range strings.Split(string(data), "\n") {
		upper := strings.ToUpper(strings.TrimSpace(line))
		if strings.HasPrefix(upper, "ATTACH:") || strings.HasPrefix(upper, "ATTACH;") {
			return 0, ErrInvalidUpload
		}
	}
	eventCount := bytes.Count(data, []byte("BEGIN:VEVENT"))
	if eventCount < 1 || eventCount > MaxEvents {
		return 0, ErrInvalidUpload
	}
	return eventCount, nil
}

// CompleteUpload 校验客户端直传的 .ics，复制到最终对象并登记短链。
// 上传对象和最终对象分离，避免预签名上传在有效期内改写已审核内容。
func (s *Service) CompleteUpload(
	ctx context.Context,
	code string,
	ttl time.Duration,
	owner, title, school, ip, userAgent, baseURL string,
) (*CreatedLink, error) {
	return s.CompleteUploadAs(ctx, code, ttl, owner, title, school, ip, userAgent, baseURL, "", "")
}

// CompleteUploadAs 与 CompleteUpload 相同，同时记录可信用户中心身份。
func (s *Service) CompleteUploadAs(
	ctx context.Context,
	code string,
	ttl time.Duration,
	owner, title, school, ip, userAgent, baseURL, userID, studentID string,
) (*CreatedLink, error) {
	if ttl <= 0 {
		ttl = 60 * time.Minute
	}
	if _, err := s.store.Peek(code); err == nil {
		return nil, ErrDirectCodeExists
	} else if !errors.Is(err, ErrNotFound) {
		return nil, err
	}
	uploadKey := "uploads/" + code + ".ics"
	backend := s.currentBackend()
	data, err := backend.Get(ctx, uploadKey)
	if err != nil {
		return nil, err
	}
	if len(data) > MaxUploadBytes || bytes.IndexByte(data, 0) >= 0 {
		_ = backend.Delete(ctx, uploadKey)
		return nil, ErrInvalidUpload
	}
	eventCount, err := validateUploadedICS(data)
	if err != nil {
		_ = backend.Delete(ctx, uploadKey)
		return nil, err
	}
	objectKey := code + ".ics"
	if err := backend.Put(ctx, objectKey, data, CalendarContentType,
		PutOptions{ContentDisposition: calendarDisposition}); err != nil {
		return nil, err
	}
	now := time.Now()
	record := &Record{
		Code:           code,
		CreatedAt:      now.Unix(),
		ExpiresAt:      now.Add(ttl).Unix(),
		Owner:          truncateRunes(strings.TrimSpace(owner), 40),
		Title:          truncateRunes(title, 60),
		School:         truncateRunes(school, 60),
		EventCount:     eventCount,
		Bytes:          len(data),
		Backend:        backend.Name(),
		ObjectKey:      objectKey,
		CreatorIP:      ip,
		UserAgent:      truncateRunes(userAgent, 200),
		OwnerUserID:    userID,
		OwnerStudentID: studentID,
	}
	if err := s.store.put(record); err != nil {
		_ = backend.Delete(ctx, objectKey)
		return nil, err
	}
	_ = backend.Delete(ctx, uploadKey)

	linkURL := strings.TrimRight(baseURL, "/") + "/s/" + record.Code + ".ics"
	if direct, err := backend.DirectGetURL(ctx, objectKey, ttl); err == nil && direct != "" {
		linkURL = direct
	}
	return &CreatedLink{
		Code:       record.Code,
		URL:        linkURL,
		ExpiresAt:  record.ExpiresAt,
		EventCount: record.EventCount,
		Bytes:      record.Bytes,
		Backend:    record.Backend,
	}, nil
}
