package adminauth

import (
	"path/filepath"
	"strings"
	"testing"

	"njshare/internal/database"
)

func TestBootstrapStoresBcryptHashAndVerifies(t *testing.T) {
	db, err := database.Open(filepath.Join(t.TempDir(), "test.db"))
	if err != nil {
		t.Fatalf("打开数据库失败：%v", err)
	}
	defer db.Close()
	store := New(db)
	if err := store.Bootstrap("correct horse battery staple"); err != nil {
		t.Fatalf("初始化口令失败：%v", err)
	}
	var hash string
	if err := db.QueryRow(`SELECT password_hash FROM admin_users WHERE id = 1`).Scan(&hash); err != nil {
		t.Fatalf("读取哈希失败：%v", err)
	}
	if hash == "correct horse battery staple" || !strings.HasPrefix(hash, "$2") {
		t.Fatalf("数据库未保存 bcrypt 哈希：%q", hash)
	}
	ok, err := store.Verify("correct horse battery staple")
	if err != nil || !ok {
		t.Fatalf("正确口令校验失败：ok=%v err=%v", ok, err)
	}
	ok, err = store.Verify("wrong password")
	if err != nil || ok {
		t.Fatalf("错误口令校验结果异常：ok=%v err=%v", ok, err)
	}
	// 数据库已有哈希时，后续启动可以不提供明文环境变量。
	if err := New(db).Bootstrap(""); err != nil {
		t.Fatalf("已有哈希时启动失败：%v", err)
	}
}

func TestBootstrapRequiresInitialToken(t *testing.T) {
	db, err := database.Open(filepath.Join(t.TempDir(), "test.db"))
	if err != nil {
		t.Fatalf("打开数据库失败：%v", err)
	}
	defer db.Close()
	if err := New(db).Bootstrap(""); err == nil {
		t.Fatal("空数据库且未提供 ADMIN_TOKEN 时应失败")
	}
}
