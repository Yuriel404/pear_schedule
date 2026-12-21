// Package database 打开 SQLite 并维护服务所需的表结构。
package database

import (
	"database/sql"
	"errors"
	"fmt"
	"os"

	_ "modernc.org/sqlite"
)

const schema = `
CREATE TABLE IF NOT EXISTS meta (
	key   TEXT PRIMARY KEY,
	value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS admin_users (
	id            INTEGER PRIMARY KEY CHECK (id = 1),
	password_hash TEXT NOT NULL,
	updated_at    INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS shares (
	code         TEXT PRIMARY KEY,
	created_at   INTEGER NOT NULL,
	expires_at   INTEGER NOT NULL,
	owner        TEXT NOT NULL DEFAULT '',
	title        TEXT NOT NULL DEFAULT '',
	course_count INTEGER NOT NULL DEFAULT 0,
	source       TEXT NOT NULL DEFAULT '',
	views        INTEGER NOT NULL DEFAULT 0,
	last_view_at INTEGER NOT NULL DEFAULT 0,
	creator_ip   TEXT NOT NULL DEFAULT '',
	user_agent   TEXT NOT NULL DEFAULT '',
	payload_key  TEXT NOT NULL,
	owner_user_id TEXT NOT NULL DEFAULT '',
	owner_student_id TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_shares_expires_at ON shares(expires_at);
CREATE INDEX IF NOT EXISTS idx_shares_created_at ON shares(created_at);

CREATE TABLE IF NOT EXISTS rooms (
	code       TEXT PRIMARY KEY,
	created_at INTEGER NOT NULL,
	expires_at INTEGER NOT NULL,
	owner_id   TEXT NOT NULL,
	owner_user_id TEXT NOT NULL DEFAULT '',
	owner_student_id TEXT NOT NULL DEFAULT '',
	password_hash TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_rooms_expires_at ON rooms(expires_at);

CREATE TABLE IF NOT EXISTS room_members (
	room_code    TEXT NOT NULL REFERENCES rooms(code) ON DELETE CASCADE,
	id           TEXT NOT NULL,
	nickname     TEXT NOT NULL,
	joined_at    INTEGER NOT NULL,
	updated_at   INTEGER NOT NULL,
	token_hash   TEXT NOT NULL,
	snapshot_key TEXT NOT NULL DEFAULT '',
	user_id      TEXT NOT NULL DEFAULT '',
	student_id   TEXT NOT NULL DEFAULT '',
	PRIMARY KEY (room_code, id),
	UNIQUE (room_code, nickname)
);

CREATE TABLE IF NOT EXISTS ics_links (
	code         TEXT PRIMARY KEY,
	created_at   INTEGER NOT NULL,
	expires_at   INTEGER NOT NULL,
	owner        TEXT NOT NULL DEFAULT '',
	title        TEXT NOT NULL DEFAULT '',
	school       TEXT NOT NULL DEFAULT '',
	event_count  INTEGER NOT NULL DEFAULT 0,
	bytes        INTEGER NOT NULL DEFAULT 0,
	backend      TEXT NOT NULL DEFAULT '',
	object_key   TEXT NOT NULL DEFAULT '',
	views        INTEGER NOT NULL DEFAULT 0,
	last_view_at INTEGER NOT NULL DEFAULT 0,
	creator_ip   TEXT NOT NULL DEFAULT '',
	user_agent   TEXT NOT NULL DEFAULT '',
	warnings_json TEXT NOT NULL DEFAULT '[]',
	owner_user_id TEXT NOT NULL DEFAULT '',
	owner_student_id TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_ics_links_expires_at ON ics_links(expires_at);
CREATE INDEX IF NOT EXISTS idx_ics_links_created_at ON ics_links(created_at);
`

// Open 打开 SQLite 数据库并执行幂等建表。
//
// 单进程服务使用单连接，保证 PRAGMA（尤其 foreign_keys 与 busy_timeout）
// 对全部查询生效；WAL 模式方便进程被强制终止后恢复。
func Open(path string) (*sql.DB, error) {
	db, err := sql.Open("sqlite", path)
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	db.SetMaxIdleConns(1)
	if err := db.Ping(); err != nil {
		_ = db.Close()
		return nil, err
	}
	for _, pragma := range []string{
		"PRAGMA busy_timeout = 5000",
		"PRAGMA foreign_keys = ON",
		"PRAGMA journal_mode = WAL",
		"PRAGMA synchronous = NORMAL",
	} {
		if _, err := db.Exec(pragma); err != nil {
			_ = db.Close()
			return nil, err
		}
	}
	if _, err := db.Exec(schema); err != nil {
		_ = db.Close()
		return nil, fmt.Errorf("初始化数据库表失败：%w", err)
	}
	if err := upgradeColumns(db); err != nil {
		_ = db.Close()
		return nil, fmt.Errorf("升级数据库列失败：%w", err)
	}
	if _, err := db.Exec(`
		CREATE UNIQUE INDEX IF NOT EXISTS idx_room_members_room_user
		ON room_members(room_code, user_id) WHERE user_id <> ''`); err != nil {
		_ = db.Close()
		return nil, fmt.Errorf("创建房间用户唯一索引失败：%w", err)
	}
	_ = os.Chmod(path, 0o600)
	return db, nil
}

func upgradeColumns(db *sql.DB) error {
	columns := []struct {
		table, column, definition string
	}{
		{"shares", "owner_user_id", "TEXT NOT NULL DEFAULT ''"},
		{"shares", "owner_student_id", "TEXT NOT NULL DEFAULT ''"},
		{"rooms", "owner_user_id", "TEXT NOT NULL DEFAULT ''"},
		{"rooms", "owner_student_id", "TEXT NOT NULL DEFAULT ''"},
		{"rooms", "password_hash", "TEXT NOT NULL DEFAULT ''"},
		{"room_members", "user_id", "TEXT NOT NULL DEFAULT ''"},
		{"room_members", "student_id", "TEXT NOT NULL DEFAULT ''"},
		{"ics_links", "owner_user_id", "TEXT NOT NULL DEFAULT ''"},
		{"ics_links", "owner_student_id", "TEXT NOT NULL DEFAULT ''"},
	}
	for _, item := range columns {
		exists, err := hasColumn(db, item.table, item.column)
		if err != nil {
			return err
		}
		if exists {
			continue
		}
		if _, err := db.Exec("ALTER TABLE " + item.table + " ADD COLUMN " + item.column + " " + item.definition); err != nil {
			return err
		}
	}
	return nil
}

func hasColumn(db *sql.DB, table, column string) (bool, error) {
	rows, err := db.Query("PRAGMA table_info(" + table + ")")
	if err != nil {
		return false, err
	}
	defer rows.Close()
	for rows.Next() {
		var cid int
		var name, columnType string
		var notNull, primaryKey int
		var defaultValue sql.NullString
		if err := rows.Scan(&cid, &name, &columnType, &notNull, &defaultValue, &primaryKey); err != nil {
			return false, err
		}
		if name == column {
			return true, nil
		}
	}
	return false, rows.Err()
}

// HasMeta 判断一次性的数据迁移标记是否已经写入。
func HasMeta(db *sql.DB, key string) (bool, error) {
	var one int
	err := db.QueryRow(`SELECT 1 FROM meta WHERE key = ?`, key).Scan(&one)
	if errors.Is(err, sql.ErrNoRows) {
		return false, nil
	}
	return err == nil, err
}

// SetMeta 写入迁移标记。
func SetMeta(db *sql.DB, key, value string) error {
	_, err := db.Exec(`
		INSERT INTO meta (key, value) VALUES (?, ?)
		ON CONFLICT(key) DO UPDATE SET value = excluded.value`, key, value)
	return err
}
