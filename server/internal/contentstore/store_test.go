package contentstore_test

import (
	"bytes"
	"context"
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
	"njshare/internal/schedule"
	"njshare/internal/share"
)

func postPresigned(target string, fields map[string]string, body []byte) error {
	var buffer bytes.Buffer
	writer := multipart.NewWriter(&buffer)
	for name, value := range fields {
		if err := writer.WriteField(name, value); err != nil {
			return err
		}
	}
	part, err := writer.CreateFormFile("file", "upload")
	if err != nil {
		return err
	}
	if _, err := part.Write(body); err != nil {
		return err
	}
	if err := writer.Close(); err != nil {
		return err
	}
	request, err := http.NewRequest(http.MethodPost, target, &buffer)
	if err != nil {
		return err
	}
	request.Header.Set("Content-Type", writer.FormDataContentType())
	response, err := http.DefaultClient.Do(request)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		raw, _ := io.ReadAll(response.Body)
		return fmt.Errorf("POST 返回 %d：%s", response.StatusCode, raw)
	}
	return nil
}

// TestS3ContentStoreRoundTrip 用内存 S3 模拟服务验证分享记录、正文和房间快照
// 都能直传写入兼容 S3 并从新实例读回。
func TestS3ContentStoreRoundTrip(t *testing.T) {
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
	defer server.Close()

	config := ics.StorageConfig{
		Driver:           "local",
		ContentDriver:    "s3",
		S3Endpoint:       server.URL,
		S3Bucket:         "bucket",
		S3Region:         "auto",
		S3AccessKey:      "key",
		S3SecretKey:      "secret",
		S3PathPrefix:     "base",
		S3ForcePathStyle: true,
	}
	backend, err := contentstore.New("shares", config, t.TempDir())
	if err != nil {
		t.Fatalf("创建内容后端失败：%v", err)
	}
	db, err := database.Open(filepath.Join(t.TempDir(), "shares.db"))
	if err != nil {
		t.Fatalf("打开分享数据库失败：%v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	store, err := share.NewStore(db, backend)
	if err != nil {
		t.Fatalf("打开分享存储失败：%v", err)
	}
	record, err := store.Create(&schedule.Payload{
		Title: "测试课表",
		Courses: []schedule.Course{{
			Title: "课程", DayIndex: 0, StartSection: 1, SectionCount: 1, Weeks: []int{1},
		}},
	}, time.Hour, "我", "127.0.0.1", "test")
	if err != nil {
		t.Fatalf("创建分享失败：%v", err)
	}
	objectKey := "base/content/shares/payloads/" + record.Code + ".json"
	mu.Lock()
	_, exists := objects[objectKey]
	mu.Unlock()
	if !exists {
		t.Fatalf("对象未写入 S3：%s", objectKey)
	}
	reopened, err := share.NewStore(db, backend)
	if err != nil {
		t.Fatalf("重新加载失败：%v", err)
	}
	got, err := reopened.Peek(record.Code)
	if err != nil {
		t.Fatalf("重新加载后找不到记录：%v", err)
	}
	if got.Title != "测试课表" {
		t.Fatalf("记录内容不正确：%+v", got)
	}

	// 分享正文直传：预签名 POST -> 服务端校验登记 -> 预签名 GET 直下。
	directCode, err := store.AllocateCode()
	if err != nil {
		t.Fatalf("分配分享码失败：%v", err)
	}
	uploadURL, uploadFields, err := store.PresignPayloadPut(context.Background(), directCode, time.Minute)
	if err != nil {
		t.Fatalf("签发正文上传地址失败：%v", err)
	}
	payloadJSON := []byte(`{"v":1,"title":"直传课表","courses":[{"title":"课程","dayIndex":0,"startSection":1,"sectionCount":1,"weeks":[1]}]}`)
	direct := &schedule.Payload{
		Version: 1, Title: "直传课表",
		Courses: []schedule.Course{{
			Title: "课程", DayIndex: 0, StartSection: 1, SectionCount: 1, Weeks: []int{1},
		}},
	}
	if err := postPresigned(uploadURL, uploadFields, payloadJSON); err != nil {
		t.Fatalf("直传正文失败：%v", err)
	}
	directRecord, err := store.CreateWithPayloadKey(context.Background(), directCode, direct, time.Hour, "我", "ip", "ua")
	if err != nil {
		t.Fatalf("登记直传分享失败：%v", err)
	}
	if directRecord.PayloadKey == "" || len(directRecord.Payload) != 0 {
		t.Fatalf("直传记录应只保存正文引用：%+v", directRecord)
	}
	downloadURL, err := store.PresignPayloadGet(context.Background(), directRecord.PayloadKey, time.Minute)
	if err != nil {
		t.Fatalf("签发正文下载地址失败：%v", err)
	}
	response, err := http.Get(downloadURL)
	if err != nil {
		t.Fatalf("下载正文失败：%v", err)
	}
	body, _ := io.ReadAll(response.Body)
	_ = response.Body.Close()
	if response.StatusCode != 200 || !strings.Contains(string(body), "直传课表") {
		t.Fatalf("正文下载结果不正确：status=%d body=%s", response.StatusCode, body)
	}

	// 房间快照直传：预签名 POST -> 校验创建 -> 预签名 GET 直下。
	roomBackend, err := contentstore.New("rooms", config, t.TempDir())
	if err != nil {
		t.Fatalf("创建房间后端失败：%v", err)
	}
	roomDB, err := database.Open(filepath.Join(t.TempDir(), "rooms.db"))
	if err != nil {
		t.Fatalf("打开房间数据库失败：%v", err)
	}
	t.Cleanup(func() { _ = roomDB.Close() })
	rooms, err := room.NewService(roomDB, func() time.Duration { return time.Hour }, roomBackend)
	if err != nil {
		t.Fatalf("创建房间服务失败：%v", err)
	}
	uploadID, roomUploadURL, roomUploadFields, err := rooms.UploadSnapshotURL(context.Background(), time.Minute)
	if err != nil {
		t.Fatalf("签发快照上传地址失败：%v", err)
	}
	snapshotJSON := []byte(`{"n":"我","a":1795717000,"extra":"should-drop","c":[{"t":"直传快照","d":0,"s":0,"c":2,"w":[1]}]}`)
	if err := postPresigned(roomUploadURL, roomUploadFields, snapshotJSON); err != nil {
		t.Fatalf("直传快照失败：%v", err)
	}
	createdRoom, err := rooms.CreateFromUpload(context.Background(), "我", uploadID)
	if err != nil {
		t.Fatalf("从直传快照创建房间失败：%v", err)
	}
	roomView, err := rooms.Get(createdRoom.Code)
	if err != nil {
		t.Fatalf("读取房间失败：%v", err)
	}
	if len(roomView.Members) != 1 || roomView.Members[0].SnapshotKey == "" {
		t.Fatalf("房间成员应引用快照对象：%+v", roomView.Members)
	}
	snapshotURL, err := rooms.SnapshotGetURL(context.Background(), roomView.Members[0].SnapshotKey, time.Minute)
	if err != nil {
		t.Fatalf("签发快照下载地址失败：%v", err)
	}
	snapshotResponse, err := http.Get(snapshotURL)
	if err != nil {
		t.Fatalf("下载快照失败：%v", err)
	}
	snapshotBody, _ := io.ReadAll(snapshotResponse.Body)
	_ = snapshotResponse.Body.Close()
	if snapshotResponse.StatusCode != 200 || !strings.Contains(string(snapshotBody), "直传快照") ||
		strings.Contains(string(snapshotBody), "should-drop") {
		t.Fatalf("快照下载结果不正确：status=%d body=%s", snapshotResponse.StatusCode, snapshotBody)
	}
}
