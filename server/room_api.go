package main

import (
	"errors"
	"net/http"
	"strings"

	"njshare/internal/room"
)

type roomSnapshotRequest struct {
	Nickname string        `json:"nickname"`
	Snapshot room.Snapshot `json:"snapshot"`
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
	if !a.limiter.allow("room-create:"+ip, 5) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "创建过于频繁，请稍后再试")
		return
	}
	var request roomSnapshotRequest
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	created, err := a.rooms.Create(request.Nickname, request.Snapshot)
	if err != nil {
		roomError(w, err)
		return
	}
	a.audit.Append(shareEntry("room_create", created.Code, ip, ""))
	writeJSON(w, http.StatusOK, created)
}

func (a *application) handleRoomJoin(w http.ResponseWriter, r *http.Request) {
	settings := a.settings.Snapshot()
	if !settings.RoomsEnabled {
		writeError(w, http.StatusForbidden, "rooms_disabled", "房间功能已关闭")
		return
	}
	ip := clientIP(r)
	// 加入是最需要防枚举的动作：按 IP 与房间号两个维度分别限流。
	if !a.limiter.allow("room-join:"+ip, 10) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "加入过于频繁，请稍后再试")
		return
	}
	code := r.PathValue("code")
	if !a.limiter.allow("room-join-code:"+code, 30) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "该房间尝试次数过多")
		return
	}
	var request roomSnapshotRequest
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	created, err := a.rooms.Join(code, request.Nickname, request.Snapshot)
	if err != nil {
		roomError(w, err)
		return
	}
	a.audit.Append(shareEntry("room_join", code, ip, "成员 "+itoa(len(created.Room.Members))))
	writeJSON(w, http.StatusOK, created)
}

func (a *application) handleRoomGet(w http.ResponseWriter, r *http.Request) {
	ip := clientIP(r)
	if !a.limiter.allow("room-get:"+ip, 60) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "请求过于频繁，请稍后再试")
		return
	}
	view, err := a.rooms.Get(r.PathValue("code"))
	if err != nil {
		roomError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, view)
}

func (a *application) handleRoomUpdate(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Token    string         `json:"token"`
		Nickname *string        `json:"nickname"`
		Snapshot *room.Snapshot `json:"snapshot"`
	}
	if err := readJSON(w, r, &request); err != nil {
		return
	}
	view, err := a.rooms.Update(
		r.PathValue("code"), r.PathValue("id"), request.Token,
		request.Nickname, request.Snapshot)
	if err != nil {
		roomError(w, err)
		return
	}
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
