package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"testing"
	"time"

	"njshare/internal/contentstore"
	"njshare/internal/database"
	"njshare/internal/ics"
	"njshare/internal/room"
	"njshare/internal/share"
	"njshare/internal/usercenter"
)

type directTestVerifier struct{}

func (directTestVerifier) Verify(ctx context.Context, token string) (usercenter.Identity, error) {
	if token != "test-token" {
		return usercenter.Identity{}, errors.New("bad token")
	}
	return usercenter.Identity{Subject: "test-subject", StudentID: "2026000001", DisplayName: "测试同学"}, nil
}

func fakeS3ForDirectTest(t *testing.T) (*httptest.Server, map[string][]byte, *sync.Mutex) {
	t.Helper()
	var mu sync.Mutex
	objects := make(map[string][]byte)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		if r.URL.Query().Get("list-type") == "2" {
			prefix := r.URL.Query().Get("prefix")
			keys := make([]string, 0)
			for key := range objects {
				if strings.HasPrefix(key, prefix) {
					keys = append(keys, key)
				}
			}
			sort.Strings(keys)
			var body strings.Builder
			body.WriteString("<ListBucketResult><IsTruncated>false</IsTruncated>")
			for _, key := range keys {
				body.WriteString("<Contents><Key>" + key + "</Key></Contents>")
			}
			body.WriteString("</ListBucketResult>")
			w.Header().Set("Content-Type", "application/xml")
			_, _ = fmt.Fprint(w, body.String())
			return
		}
		key := strings.TrimPrefix(r.URL.Path, "/bucket/")
		switch r.Method {
		case http.MethodPost:
			if err := r.ParseMultipartForm(8 << 20); err != nil {
				w.WriteHeader(http.StatusBadRequest)
				return
			}
			file, _, err := r.FormFile("file")
			if err != nil {
				w.WriteHeader(http.StatusBadRequest)
				return
			}
			data, _ := io.ReadAll(file)
			_ = file.Close()
			objects[r.FormValue("key")] = data
			w.WriteHeader(http.StatusNoContent)
		case http.MethodPut:
			data, _ := io.ReadAll(r.Body)
			objects[key] = data
			w.WriteHeader(http.StatusOK)
		case http.MethodGet:
			data, ok := objects[key]
			if !ok {
				w.WriteHeader(http.StatusNotFound)
				return
			}
			_, _ = w.Write(data)
		case http.MethodDelete:
			delete(objects, key)
			w.WriteHeader(http.StatusNoContent)
		default:
			w.WriteHeader(http.StatusMethodNotAllowed)
		}
	}))
	t.Cleanup(server.Close)
	return server, objects, &mu
}

func TestDirectShareAndRoomHTTPFlow(t *testing.T) {
	s3, _, _ := fakeS3ForDirectTest(t)
	dir := t.TempDir()
	settings, err := share.OpenSettings(dir)
	if err != nil {
		t.Fatalf("打开配置失败：%v", err)
	}
	audit, err := share.NewAuditLog(dir)
	if err != nil {
		t.Fatalf("打开审计日志失败：%v", err)
	}
	config := ics.StorageConfig{
		Driver:           "local",
		ContentDriver:    "s3",
		S3Endpoint:       s3.URL,
		S3Bucket:         "bucket",
		S3Region:         "auto",
		S3AccessKey:      "key",
		S3SecretKey:      "secret",
		S3ForcePathStyle: true,
	}
	shareBackend, err := contentstore.New("shares", config, dir)
	if err != nil {
		t.Fatalf("创建分享后端失败：%v", err)
	}
	db, err := database.Open(filepath.Join(dir, "test.db"))
	if err != nil {
		t.Fatalf("打开数据库失败：%v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	shareStore, err := share.NewStore(db, shareBackend)
	if err != nil {
		t.Fatalf("创建分享存储失败：%v", err)
	}
	roomBackend, err := contentstore.New("rooms", config, dir)
	if err != nil {
		t.Fatalf("创建房间后端失败：%v", err)
	}
	roomService, err := room.NewService(db, func() time.Duration {
		return time.Duration(settings.Snapshot().RoomTTLMinutes) * time.Minute
	}, roomBackend)
	if err != nil {
		t.Fatalf("创建房间服务失败：%v", err)
	}
	storageStore, err := ics.OpenStorageConfig(dir)
	if err != nil {
		t.Fatalf("打开存储配置失败：%v", err)
	}
	if err := storageStore.Update(func(value *ics.StorageConfig) {
		value.Driver = "s3"
		value.ContentDriver = "s3"
		value.S3Endpoint = s3.URL
		value.S3Bucket = "bucket"
		value.S3Region = "auto"
		value.S3AccessKey = "key"
		value.S3SecretKey = "secret"
		value.S3ForcePathStyle = true
	}); err != nil {
		t.Fatalf("保存存储配置失败：%v", err)
	}
	icsService, err := ics.NewService(db, dir, storageStore)
	if err != nil {
		t.Fatalf("创建日历服务失败：%v", err)
	}
	app := &application{
		store:        shareStore,
		settings:     settings,
		audit:        audit,
		rooms:        roomService,
		ics:          icsService,
		authRequired: true,
		userCenter:   directTestVerifier{},
		limiter:      newLimiter(),
	}
	httpServer := httptest.NewServer(app.routes())
	defer httpServer.Close()
	client := httpServer.Client()

	postJSON := func(url string, body any, target any) int {
		t.Helper()
		raw, _ := json.Marshal(body)
		request, _ := http.NewRequest(http.MethodPost, url, bytes.NewReader(raw))
		request.Header.Set("Content-Type", "application/json")
		request.Header.Set("Authorization", "Bearer test-token")
		response, err := client.Do(request)
		if err != nil {
			t.Fatalf("POST %s 失败：%v", url, err)
		}
		defer response.Body.Close()
		data, _ := io.ReadAll(response.Body)
		if target != nil && len(data) > 0 {
			_ = json.Unmarshal(data, target)
		}
		return response.StatusCode
	}
	upload := func(ticket map[string]any, body []byte) {
		t.Helper()
		url, _ := ticket["uploadUrl"].(string)
		rawFields, ok := ticket["fields"].(map[string]any)
		if url == "" || !ok {
			t.Fatalf("上传凭证不完整：%+v", ticket)
		}
		var buffer bytes.Buffer
		writer := multipart.NewWriter(&buffer)
		for name, value := range rawFields {
			_ = writer.WriteField(name, value.(string))
		}
		part, _ := writer.CreateFormFile("file", "upload")
		_, _ = part.Write(body)
		_ = writer.Close()
		request, _ := http.NewRequest(http.MethodPost, url, &buffer)
		request.Header.Set("Content-Type", writer.FormDataContentType())
		response, err := client.Do(request)
		if err != nil {
			t.Fatalf("POST %s 失败：%v", url, err)
		}
		_ = response.Body.Close()
		if response.StatusCode < 200 || response.StatusCode >= 300 {
			t.Fatalf("预签名上传返回 %d", response.StatusCode)
		}
	}
	getJSON := func(url string, extraHeaders ...map[string]string) map[string]any {
		t.Helper()
		request, _ := http.NewRequest(http.MethodGet, url, nil)
		if strings.HasPrefix(url, httpServer.URL) {
			request.Header.Set("Authorization", "Bearer test-token")
		}
		for _, headers := range extraHeaders {
			for key, value := range headers {
				request.Header.Set(key, value)
			}
		}
		response, err := client.Do(request)
		if err != nil {
			t.Fatalf("GET %s 失败：%v", url, err)
		}
		defer response.Body.Close()
		data, _ := io.ReadAll(response.Body)
		var out map[string]any
		if err := json.Unmarshal(data, &out); err != nil {
			t.Fatalf("GET %s 返回非 JSON：%s", url, data)
		}
		return out
	}

	// 分享码：先签预签名 POST 凭证，再直传正文，最后完成登记。
	var shareTicket map[string]any
	if status := postJSON(httpServer.URL+"/api/v1/shares/upload-url", map[string]any{"owner": "我"}, &shareTicket); status != 200 {
		t.Fatalf("分享上传地址申请失败：%d %+v", status, shareTicket)
	}
	code := shareTicket["code"].(string)
	upload(shareTicket, []byte(`{"v":1,"title":"直传课表","courses":[{"title":"课程","dayIndex":0,"startSection":1,"sectionCount":1,"weeks":[1]}]}`))
	var completed map[string]any
	if status := postJSON(httpServer.URL+"/api/v1/shares/"+code+"/complete", map[string]any{"owner": "我"}, &completed); status != 200 {
		t.Fatalf("分享完成登记失败：%d %+v", status, completed)
	}
	shareMeta := getJSON(httpServer.URL + "/api/v1/shares/" + code)
	if _, ok := shareMeta["payload"]; ok {
		t.Fatalf("直传分享元数据响应不应内联正文：%+v", shareMeta)
	}
	payloadURL, _ := shareMeta["payloadUrl"].(string)
	if payloadURL == "" {
		t.Fatalf("直传分享缺少 payloadUrl：%+v", shareMeta)
	}
	if body := getJSON(payloadURL); body["title"] != "直传课表" {
		t.Fatalf("直下正文不正确：%+v", body)
	}

	// 房间：先签快照 POST 凭证，再直传并带 snapshotUploadId 建房。
	var roomTicket map[string]any
	if status := postJSON(httpServer.URL+"/api/v1/rooms/upload-url", map[string]any{}, &roomTicket); status != 200 {
		t.Fatalf("房间上传地址申请失败：%d %+v", status, roomTicket)
	}
	uploadID := roomTicket["uploadId"].(string)
	upload(roomTicket, []byte(`{"n":"我","a":1795717000,"c":[{"t":"直传快照","d":0,"s":0,"c":2,"w":[1]}]}`))
	var roomCreated map[string]any
	if status := postJSON(httpServer.URL+"/api/v1/rooms", map[string]any{
		"nickname": "我", "snapshotUploadId": uploadID, "password": "1234",
	}, &roomCreated); status != 200 {
		t.Fatalf("直传快照创建房间失败：%d %+v", status, roomCreated)
	}
	roomCode := roomCreated["code"].(string)
	roomView := getJSON(httpServer.URL+"/api/v1/rooms/"+roomCode, map[string]string{
		"X-Room-Member-Id": roomCreated["memberId"].(string),
		"X-Room-Token":     roomCreated["token"].(string),
	})
	members := roomView["members"].([]any)
	member := members[0].(map[string]any)
	snapshotURL, _ := member["snapshotUrl"].(string)
	if snapshotURL == "" {
		t.Fatalf("房间成员缺少 snapshotUrl：%+v", member)
	}
	if snapshot := getJSON(snapshotURL); snapshot["n"] != "我" {
		t.Fatalf("直下房间快照不正确：%+v", snapshot)
	}

	// 日历：客户端本地渲染 .ics，直传后由服务端登记并返回直链。
	var icsTicket map[string]any
	if status := postJSON(httpServer.URL+"/api/v1/ics/upload-url", map[string]any{}, &icsTicket); status != 200 {
		t.Fatalf("日历上传地址申请失败：%d %+v", status, icsTicket)
	}
	icsCode := icsTicket["code"].(string)
	icsContent := "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:abc-1@example.com\r\n" +
		"DTSTAMP:20261127T000000Z\r\nDTSTART:20260831T000000Z\r\nDTEND:20260831T015000Z\r\n" +
		"SUMMARY:直传日历\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
	upload(icsTicket, []byte(icsContent))
	var icsCreated map[string]any
	if status := postJSON(httpServer.URL+"/api/v1/ics/"+icsCode+"/complete", map[string]any{
		"owner": "我", "title": "直传日历",
	}, &icsCreated); status != 200 {
		t.Fatalf("日历完成登记失败：%d %+v", status, icsCreated)
	}
	icsURL, _ := icsCreated["url"].(string)
	if icsURL == "" {
		t.Fatalf("直传日历缺少下载地址：%+v", icsCreated)
	}
	response, err := client.Get(icsURL)
	if err != nil {
		t.Fatalf("下载直传日历失败：%v", err)
	}
	icsBody, _ := io.ReadAll(response.Body)
	_ = response.Body.Close()
	if response.StatusCode != 200 || !strings.Contains(string(icsBody), "SUMMARY:直传日历") {
		t.Fatalf("直传日历下载结果不正确：status=%d body=%s", response.StatusCode, icsBody)
	}
}
