package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"njshare/internal/ics"
	"njshare/internal/room"
)

type roomSnapshotRequest struct {
	Nickname         string        `json:"nickname"`
	Snapshot         room.Snapshot `json:"snapshot"`
	SnapshotUploadID string        `json:"snapshotUploadId"`
	Password         string        `json:"password"`
	TTLMinutes       *int          `json:"ttlMinutes"`
}

// handleRoomUploadURL 为房间快照签发 S3 PUT 地址。
func (a *application) handleRoomUploadURL(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.RoomsEnabled {
		writeError(w, http.StatusForbidden, "rooms_disabled", "房间功能已关闭")
		return
	}
	if !a.allowRequest(r, "room-upload", 20) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "上传过于频繁，请稍后再试")
		return
	}
	uploadID, uploadURL, fields, err := a.rooms.UploadSnapshotURL(r.Context(), 10*time.Minute)
	if err != nil {
		if errors.Is(err, ics.ErrDirectUnsupported) {
			writeError(w, http.StatusBadRequest, "direct_unavailable", "当前未启用 S3 直传")
			return
		}
		writeError(w, http.StatusBadGateway, "presign_failed", "生成上传地址失败")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"uploadId":  uploadID,
		"uploadUrl": uploadURL,
		"method":    "POST",
		"fields":    fields,
		"expiresAt": time.Now().Add(10 * time.Minute).Unix(),
	})
}

// hydrateRoom 把引用了独立快照对象的成员补成预签名下载地址，
// 当前后端不支持预签名时回退为内联快照。
func (a *application) hydrateRoom(ctx context.Context, view *room.PublicRoom) {
	if view == nil {
		return
	}
	ttl := 10 * time.Minute
	if view.ExpiresAt > 0 {
		if remaining := time.Until(time.Unix(view.ExpiresAt, 0)); remaining > 0 && remaining < ttl {
			ttl = remaining
		}
	}
	for index := range view.Members {
		key := view.Members[index].SnapshotKey
		if key == "" {
			continue
		}
		if target, err := a.rooms.SnapshotGetURL(ctx, key, ttl); err == nil && target != "" {
			view.Members[index].SnapshotURL = target
			view.Members[index].Snapshot = room.Snapshot{}
			continue
		}
		if raw, err := a.rooms.ReadSnapshot(ctx, key); err == nil {
			var snapshot room.Snapshot
			if json.Unmarshal(raw, &snapshot) == nil {
				view.Members[index].Snapshot = snapshot
			}
		}
	}
}

func (a *application) writeRoomCreated(ctx context.Context, w http.ResponseWriter, created *room.Created) {
	a.hydrateRoom(ctx, &created.Room)
	writeJSON(w, http.StatusOK, created)
}

func roomError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, room.ErrNotFound):
		writeError(w, http.StatusNotFound, "room_not_found", "房间不存在或已过期")
	case errors.Is(err, room.ErrFull):
		writeError(w, http.StatusConflict, "room_full", "房间人数已满")
	case errors.Is(err, room.ErrNicknameTaken):
		writeError(w, http.StatusConflict, "nickname_taken", "昵称已被占用，换一个再试")
	case errors.Is(err, room.ErrForbidden):
		writeError(w, http.StatusForbidden, "room_forbidden", "没有权限执行该操作")
	case errors.Is(err, room.ErrAlreadyJoined):
		writeError(w, http.StatusConflict, "already_joined", "你已经在这个房间中")
	case errors.Is(err, room.ErrInvalidPIN):
		writeError(w, http.StatusBadRequest, "invalid_pin", "访问密码需为 4 位数字")
	case errors.Is(err, room.ErrWrongPIN):
		writeError(w, http.StatusForbidden, "wrong_pin", "房间号或密码不正确")
	case errors.Is(err, room.ErrInvalidLifetime):
		writeError(w, http.StatusBadRequest, "invalid_ttl", "房间有效期不合法")
	case errors.Is(err, room.ErrPermanentLimit):
		writeError(w, http.StatusConflict, "permanent_limit", "永久房间数量已达上限")
	default:
		writeError(w, http.StatusBadRequest, "room_failed", err.Error())
	}
}

func (a *application) handleRoomCreate(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.RoomsEnabled {
		writeError(w, http.StatusForbidden, "rooms_disabled", "房间功能已关闭")
		return
	}
	ip := clientIP(r)
	if !a.allowRequest(r, "room-create", 5) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "创建过于频繁，请稍后再试")
		return
	}
	var request roomSnapshotRequest
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	if !room.ValidPIN(request.Password) {
		writeError(w, http.StatusBadRequest, "invalid_pin", "访问密码需为 4 位数字")
		return
	}
	lifetime := room.LifetimeDefault
	if request.TTLMinutes != nil {
		lifetime = *request.TTLMinutes
		if err := room.ValidateLifetimeMinutes(lifetime); err != nil {
			roomError(w, err)
			return
		}
	}
	identity := identityOf(r)
	created, err := func() (*room.Created, error) {
		if id := strings.TrimSpace(request.SnapshotUploadID); id != "" {
			return a.rooms.CreateFromUploadAsWithLifetime(r.Context(), request.Nickname, id,
				identity.Subject, identity.StudentID, request.Password, lifetime)
		}
		return a.rooms.CreateAsWithLifetime(request.Nickname, request.Snapshot,
			identity.Subject, identity.StudentID, request.Password, lifetime)
	}()
	if err != nil {
		roomError(w, err)
		return
	}
	a.audit.Append(shareEntry("room_create", created.Code, ip, ""))
	a.count("roomCreated", 1)
	a.writeRoomCreated(r.Context(), w, created)
}

func (a *application) handleRoomJoin(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.RoomsEnabled {
		writeError(w, http.StatusForbidden, "rooms_disabled", "房间功能已关闭")
		return
	}
	ip := clientIP(r)
	// 加入是最需要防枚举的动作：按客户端标识、IP 兜底与房间号分别限流。
	if !a.allowRequest(r, "room-join", 10) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "加入过于频繁，请稍后再试")
		return
	}
	code := r.PathValue("code")
	if !a.limiter.allow("room-join-code:"+code, 5) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "该房间尝试次数过多")
		return
	}
	var request roomSnapshotRequest
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	if !room.ValidPIN(request.Password) {
		writeError(w, http.StatusBadRequest, "invalid_pin", "访问密码需为 4 位数字")
		return
	}
	identity := identityOf(r)
	created, err := func() (*room.Created, error) {
		if id := strings.TrimSpace(request.SnapshotUploadID); id != "" {
			return a.rooms.JoinFromUploadAs(r.Context(), code, request.Nickname, id,
				identity.Subject, identity.StudentID, request.Password)
		}
		return a.rooms.JoinAs(code, request.Nickname, request.Snapshot,
			identity.Subject, identity.StudentID, request.Password)
	}()
	if err != nil {
		roomError(w, err)
		return
	}
	a.audit.Append(shareEntry("room_join", code, ip, "成员 "+itoa(len(created.Room.Members))))
	a.count("roomJoined", 1)
	a.writeRoomCreated(r.Context(), w, created)
}

func (a *application) handleRoomGet(w http.ResponseWriter, r *http.Request) {
	if !a.allowRequest(r, "room-get", 60) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "请求过于频繁，请稍后再试")
		return
	}
	view, err := a.rooms.GetForMember(r.PathValue("code"),
		r.Header.Get("X-Room-Member-Id"), r.Header.Get("X-Room-Token"))
	if err != nil {
		roomError(w, err)
		return
	}
	a.count("roomViewed", 1)
	a.hydrateRoom(r.Context(), view)
	writeJSON(w, http.StatusOK, view)
}

func (a *application) handleRoomUpdate(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Token            string         `json:"token"`
		Nickname         *string        `json:"nickname"`
		Snapshot         *room.Snapshot `json:"snapshot"`
		SnapshotUploadID string         `json:"snapshotUploadId"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	code := r.PathValue("code")
	memberID := r.PathValue("id")
	var view *room.PublicRoom
	var err error
	if id := strings.TrimSpace(request.SnapshotUploadID); id != "" {
		view, err = a.rooms.UpdateFromUpload(r.Context(), code, memberID, request.Token, id)
	} else {
		view, err = a.rooms.Update(code, memberID, request.Token, request.Nickname, request.Snapshot)
	}
	if err != nil {
		roomError(w, err)
		return
	}
	a.count("roomUpdated", 1)
	a.hydrateRoom(r.Context(), view)
	writeJSON(w, http.StatusOK, view)
}

func (a *application) handleRoomRemoveMember(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Token string `json:"token"`
		Actor string `json:"actor"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	code := r.PathValue("code")
	target := r.PathValue("id")
	actor := strings.TrimSpace(request.Actor)
	var err error
	if actor == "" || actor == target {
		err = a.rooms.Leave(code, target, request.Token)
	} else {
		err = a.rooms.Kick(code, actor, request.Token, target)
	}
	if err != nil {
		roomError(w, err)
		return
	}
	a.audit.Append(shareEntry("room_leave", code, clientIP(r), "成员 "+target))
	a.count("roomLeft", 1)
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (a *application) handleRoomDissolve(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Token    string `json:"token"`
		MemberID string `json:"memberId"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	code := r.PathValue("code")
	if err := a.rooms.Dissolve(code, request.MemberID, request.Token); err != nil {
		roomError(w, err)
		return
	}
	a.audit.Append(shareEntry("room_dissolve", code, clientIP(r), ""))
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (a *application) handleAdminRooms(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query().Get("q")
	page, _ := parsePositive(r.URL.Query().Get("page"), 1)
	size, _ := parsePositive(r.URL.Query().Get("size"), 20)
	if size > 200 {
		size = 200
	}
	items, total := a.rooms.List(query, (page-1)*size, size)
	writeJSON(w, http.StatusOK, map[string]any{
		"items": items,
		"total": total,
		"page":  page,
		"size":  size,
		"stats": a.rooms.Stats(),
	})
}

func (a *application) handleAdminRoomDelete(w http.ResponseWriter, r *http.Request) {
	code := r.PathValue("code")
	if err := a.rooms.DissolveByAdmin(code); err != nil {
		writeError(w, http.StatusInternalServerError, "delete_failed", "删除失败")
		return
	}
	a.audit.Append(shareEntry("admin_room_delete", code, clientIP(r), ""))
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}
