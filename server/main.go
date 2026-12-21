// 课表分享服务：本站分享码 + WakeUp 口令解析 + 管理后台。
package main

import (
	"context"
	"errors"
	"flag"
	"log"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"njshare/internal/adminauth"
	"njshare/internal/contentstore"
	"njshare/internal/database"
	"njshare/internal/ics"
	"njshare/internal/room"
	"njshare/internal/share"
	"njshare/internal/stats"
	"njshare/internal/usercenter"
	"njshare/internal/wakeup"
)

func main() {
	addr := flag.String("addr", envOr("ADDR", ":8080"), "监听地址")
	dataDir := flag.String("data", envOr("DATA_DIR", "./data"), "数据目录")
	adminToken := flag.String("admin-token", envOr("ADMIN_TOKEN", ""), "管理后台口令；由环境变量 ADMIN_TOKEN 或 systemd EnvironmentFile 提供")
	flag.Parse()
	if err := os.MkdirAll(*dataDir, 0o750); err != nil {
		log.Fatalf("创建数据目录失败：%v", err)
	}

	settings, err := share.OpenSettings(*dataDir)
	if err != nil {
		log.Fatalf("读取配置失败：%v", err)
	}
	db, err := database.Open(filepath.Join(*dataDir, "njshare.db"))
	if err != nil {
		log.Fatalf("打开 SQLite 数据库失败：%v", err)
	}
	defer db.Close()
	authStore := adminauth.New(db)
	if err := authStore.Bootstrap(strings.TrimSpace(*adminToken)); err != nil {
		log.Fatalf("初始化管理口令失败：%v", err)
	}
	authRequired := envBool("USER_CENTER_REQUIRED", false)
	var ucVerifier userVerifier
	if authRequired {
		verifier, err := usercenter.New(usercenter.Config{
			Issuer:   envOr("USER_CENTER_ISSUER", usercenter.DefaultIssuer),
			Audience: envOr("USER_CENTER_CLIENT_ID", usercenter.DefaultClientID),
			JWKSURL:  os.Getenv("USER_CENTER_JWKS_URL"),
			JWKSAddr: os.Getenv("USER_CENTER_JWKS_ADDR"),
		})
		if err != nil {
			log.Fatalf("初始化用户中心验签失败：%v", err)
		}
		warmCtx, cancelWarm := context.WithTimeout(context.Background(), 10*time.Second)
		if err := verifier.Warm(warmCtx); err != nil {
			log.Printf("警告：启动时预取用户中心 JWKS 失败：%v", err)
		} else {
			log.Printf("用户中心 JWKS 预取成功")
		}
		cancelWarm()
		ucVerifier = verifier
	} else {
		log.Printf("用户中心 OAuth 校验未启用（匿名模式）")
	}
	audit, err := share.NewAuditLog(*dataDir)
	if err != nil {
		log.Fatalf("打开审计日志失败：%v", err)
	}
	statsStore, err := stats.Open(*dataDir)
	if err != nil {
		log.Fatalf("打开统计数据失败：%v", err)
	}

	storageConfig, err := ics.OpenStorageConfig(*dataDir)
	if err != nil {
		log.Fatalf("读取存储配置失败：%v", err)
	}
	icsService, err := ics.NewService(db, *dataDir, storageConfig)
	if err != nil {
		log.Fatalf("初始化日历短链服务失败：%v", err)
	}
	shareBackend, err := contentstore.New("shares", storageConfig.Snapshot(), *dataDir)
	if err != nil {
		log.Fatalf("初始化分享内容存储失败：%v", err)
	}
	store, err := share.NewStore(db, shareBackend)
	if err != nil {
		log.Fatalf("打开分享码存储失败：%v", err)
	}
	roomBackend, err := contentstore.New("rooms", storageConfig.Snapshot(), *dataDir)
	if err != nil {
		log.Fatalf("初始化房间内容存储失败：%v", err)
	}
	roomsService, err := room.NewService(db, func() time.Duration {
		return time.Duration(settings.Snapshot().RoomTTLMinutes) * time.Minute
	}, roomBackend)
	if err != nil {
		log.Fatalf("初始化房间服务失败：%v", err)
	}

	client := wakeup.NewClient(20 * time.Second)
	if host := os.Getenv("WAKEUP_API_HOST"); host != "" {
		client.APIHost = host
		client.AntispamHost = host
	}
	if host := os.Getenv("WAKEUP_ANTISPAM_HOST"); host != "" {
		client.AntispamHost = host
	}
	if androidID := os.Getenv("WAKEUP_ANDROID_ID"); androidID != "" {
		client.Device = wakeup.DefaultDevice(androidID)
	}

	app := &application{
		store:        store,
		settings:     settings,
		adminAuth:    authStore,
		authRequired: authRequired,
		userCenter:   ucVerifier,
		audit:        audit,
		stats:        statsStore,
		wakeup:       client,
		ics:          icsService,
		rooms:        roomsService,
		storage:      storageConfig,
		dataDir:      *dataDir,
		limiter:      newLimiter(),
		inflight:     newInflightGuard(),
		sessions:     newSessionStore(12 * time.Hour),
		started:      time.Now(),
	}

	go func() {
		ticker := time.NewTicker(15 * time.Second)
		defer ticker.Stop()
		for range ticker.C {
			if err := statsStore.Flush(); err != nil {
				log.Printf("写入统计数据失败：%v", err)
			}
		}
	}()

	go func() {
		ticker := time.NewTicker(5 * time.Minute)
		defer ticker.Stop()
		for range ticker.C {
			if removed := store.PurgeExpired(10 * time.Minute); removed > 0 {
				log.Printf("清理过期分享码 %d 条", removed)
			}
			if removed := icsService.Purge(context.Background(), 10*time.Minute); removed > 0 {
				log.Printf("清理过期日历短链 %d 条", removed)
			}
			if removed := roomsService.Purge(10 * time.Minute); removed > 0 {
				log.Printf("清理过期房间 %d 个", removed)
			}
			app.sessions.purge()
		}
	}()

	server := &http.Server{
		Addr:              *addr,
		Handler:           app.routes(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	go func() {
		log.Printf("分享服务已启动：http://%s  数据目录：%s",
			strings.TrimPrefix(*addr, ":"), mustAbs(*dataDir))
		log.Printf("管理后台：http://%s/admin", strings.TrimPrefix(*addr, ":"))
		if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("监听失败：%v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = server.Shutdown(ctx)
	_ = statsStore.Flush()
}

type application struct {
	store        *share.Store
	settings     *share.SettingsStore
	adminAuth    *adminauth.Store
	authRequired bool
	userCenter   userVerifier
	audit        *share.AuditLog
	stats        *stats.Store
	wakeup       *wakeup.Client
	ics          *ics.Service
	rooms        *room.Service
	storage      *ics.StorageStore
	dataDir      string
	limiter      *limiter
	inflight     *inflightGuard
	sessions     *sessionStore
	started      time.Time
}

func (a *application) routes() http.Handler {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /api/v1/health", a.handleHealth)
	mux.HandleFunc("GET /api/v1/config", a.handlePublicConfig)
	mux.HandleFunc("POST /api/v1/shares", a.requireUser(a.handleCreateShare))
	mux.HandleFunc("POST /api/v1/shares/upload-url", a.requireUser(a.handleShareUploadURL))
	mux.HandleFunc("POST /api/v1/shares/{code}/complete", a.requireUser(a.handleCompleteShare))
	mux.HandleFunc("GET /api/v1/shares/{code}", a.handleGetShare)
	mux.HandleFunc("POST /api/v1/wakeup/import", a.requireUser(a.handleWakeupImport))
	mux.HandleFunc("POST /api/v1/ics/shares", a.requireUser(a.handleIcsCreate))
	mux.HandleFunc("POST /api/v1/ics/upload-url", a.requireUser(a.handleIcsUploadURL))
	mux.HandleFunc("POST /api/v1/ics/{code}/complete", a.requireUser(a.handleIcsComplete))
	mux.HandleFunc("POST /api/v1/rooms", a.requireUser(a.handleRoomCreate))
	mux.HandleFunc("POST /api/v1/rooms/upload-url", a.requireUser(a.handleRoomUploadURL))
	mux.HandleFunc("POST /api/v1/rooms/{code}/members", a.requireUser(a.handleRoomJoin))
	mux.HandleFunc("GET /api/v1/rooms/{code}", a.requireUser(a.handleRoomGet))
	mux.HandleFunc("PUT /api/v1/rooms/{code}/members/{id}", a.requireUser(a.handleRoomUpdate))
	mux.HandleFunc("DELETE /api/v1/rooms/{code}/members/{id}", a.requireUser(a.handleRoomRemoveMember))
	mux.HandleFunc("DELETE /api/v1/rooms/{code}", a.requireUser(a.handleRoomDissolve))
	mux.HandleFunc("GET /s/{name}", a.handleIcsFile)

	mux.HandleFunc("GET /admin", a.handleAdminPage)
	mux.HandleFunc("POST /admin/api/login", a.handleAdminLogin)
	mux.HandleFunc("POST /admin/api/logout", a.handleAdminLogout)
	mux.HandleFunc("GET /admin/api/overview", a.requireAdmin(a.handleAdminOverview))
	mux.HandleFunc("GET /admin/api/stats", a.requireAdmin(a.handleAdminStats))
	mux.HandleFunc("GET /admin/api/metrics", a.requireAdmin(a.handleAdminMetrics))
	mux.HandleFunc("GET /admin/api/shares", a.requireAdmin(a.handleAdminShares))
	mux.HandleFunc("GET /admin/api/shares/{code}", a.requireAdmin(a.handleAdminShareDetail))
	mux.HandleFunc("DELETE /admin/api/shares/{code}", a.requireAdmin(a.handleAdminDeleteShare))
	mux.HandleFunc("GET /admin/api/settings", a.requireAdmin(a.handleAdminGetSettings))
	mux.HandleFunc("PUT /admin/api/settings", a.requireAdmin(a.handleAdminPutSettings))
	mux.HandleFunc("GET /admin/api/audit", a.requireAdmin(a.handleAdminAudit))
	mux.HandleFunc("GET /admin/api/audit/export", a.requireAdmin(a.handleAdminAuditExport))
	mux.HandleFunc("POST /admin/api/import-test", a.requireAdmin(a.handleAdminImportTest))
	mux.HandleFunc("GET /admin/api/ics", a.requireAdmin(a.handleAdminIcsList))
	mux.HandleFunc("GET /admin/api/ics/{code}", a.requireAdmin(a.handleAdminIcsDetail))
	mux.HandleFunc("DELETE /admin/api/ics/{code}", a.requireAdmin(a.handleAdminIcsDelete))
	mux.HandleFunc("GET /admin/api/storage", a.requireAdmin(a.handleAdminStorageGet))
	mux.HandleFunc("PUT /admin/api/storage", a.requireAdmin(a.handleAdminStoragePut))
	mux.HandleFunc("GET /admin/api/rooms", a.requireAdmin(a.handleAdminRooms))
	mux.HandleFunc("DELETE /admin/api/rooms/{code}", a.requireAdmin(a.handleAdminRoomDelete))

	return a.withCORS(mux)
}

func (a *application) withCORS(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/api/") {
			w.Header().Set("Access-Control-Allow-Origin", "*")
			w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
			w.Header().Set("Access-Control-Allow-Headers", "Content-Type, X-Client-Id, Authorization, X-Room-Member-Id, X-Room-Token")
			w.Header().Set("Access-Control-Max-Age", "86400")
			if r.Method == http.MethodOptions {
				w.WriteHeader(http.StatusNoContent)
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}

func envOr(key, fallback string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return fallback
}

// envBool 读取布尔环境变量；未设置时返回 fallback。
func envBool(key string, fallback bool) bool {
	value, ok := os.LookupEnv(key)
	if !ok {
		return fallback
	}
	switch strings.ToLower(strings.TrimSpace(value)) {
	case "1", "true", "yes", "on":
		return true
	case "0", "false", "no", "off":
		return false
	default:
		return fallback
	}
}

func mustAbs(path string) string {
	abs, err := filepath.Abs(path)
	if err != nil {
		return path
	}
	return abs
}
