// Package adminauth 在 SQLite 中保存管理口令的 bcrypt 哈希并校验登录。
package adminauth

import (
	"database/sql"
	"errors"
	"time"

	"golang.org/x/crypto/bcrypt"
)

// Store 提供管理口令的初始化与校验。
type Store struct {
	db *sql.DB
}

// New 创建管理鉴权存储。
func New(db *sql.DB) *Store {
	return &Store{db: db}
}

// Bootstrap 在有初始口令时更新数据库中的哈希；口令为空时只检查库中
// 是否已有可用哈希。这样首次启动可用环境变量引导，之后可移除明文口令。
func (s *Store) Bootstrap(token string) error {
	if token != "" {
		hash, err := bcrypt.GenerateFromPassword([]byte(token), bcrypt.DefaultCost)
		if err != nil {
			return err
		}
		_, err = s.db.Exec(`
			INSERT INTO admin_users (id, password_hash, updated_at)
			VALUES (1, ?, ?)
			ON CONFLICT(id) DO UPDATE SET password_hash = excluded.password_hash,
				updated_at = excluded.updated_at`,
			string(hash), time.Now().Unix())
		return err
	}
	var count int
	if err := s.db.QueryRow(`SELECT COUNT(*) FROM admin_users WHERE id = 1`).Scan(&count); err != nil {
		return err
	}
	if count == 0 {
		return errors.New("未初始化管理口令：请先在 ADMIN_TOKEN 环境变量中设置一次")
	}
	return nil
}

// Verify 校验明文口令是否匹配数据库中的 bcrypt 哈希。
func (s *Store) Verify(token string) (bool, error) {
	if token == "" {
		return false, nil
	}
	var hash string
	err := s.db.QueryRow(`SELECT password_hash FROM admin_users WHERE id = 1`).Scan(&hash)
	if errors.Is(err, sql.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	err = bcrypt.CompareHashAndPassword([]byte(hash), []byte(token))
	if err == nil {
		return true, nil
	}
	if errors.Is(err, bcrypt.ErrMismatchedHashAndPassword) {
		return false, nil
	}
	return false, err
}
