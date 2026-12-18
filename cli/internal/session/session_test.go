package session

import (
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"path/filepath"
	"testing"
)

func TestSaveLoadAndJar(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "session.json")
	jar, err := cookiejar.New(nil)
	if err != nil {
		t.Fatal(err)
	}
	u, _ := url.Parse("https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do")
	jar.SetCookies(u, []*http.Cookie{
		{Name: "JSESSIONID", Value: "abc", Path: "/njlgdx"},
		{Name: "MOD_AUTH_CAS", Value: "xyz", Path: "/"},
	})
	data := FromJar(jar)
	data.StudentID = "9231031301"
	if len(data.Cookies) < 2 {
		t.Fatalf("captured cookies = %+v", data.Cookies)
	}
	for _, c := range data.Cookies {
		if c.Domain == "" {
			t.Fatalf("cookie %q 的域名没有被补全", c.Name)
		}
	}
	if err := Save(path, data); err != nil {
		t.Fatal(err)
	}
	loaded, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if loaded.StudentID != "9231031301" {
		t.Fatalf("student id = %q", loaded.StudentID)
	}
	restoredJar, err := loaded.Jar()
	if err != nil {
		t.Fatal(err)
	}
	cookies := restoredJar.Cookies(u)
	if len(cookies) == 0 {
		t.Fatalf("restored jar has no cookies for bkjw: %+v", loaded.Cookies)
	}
}
