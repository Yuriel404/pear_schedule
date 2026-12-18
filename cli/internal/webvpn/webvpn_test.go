package webvpn

import (
	"strings"
	"testing"
)

func TestEncodeHostKnownValue(t *testing.T) {
	got := EncodeHost("202.119.81.112")
	want := "77726476706e69737468656265737421a2a713d27661311e2659c7fdc907"
	if got != want {
		t.Fatalf("EncodeHost = %s, want %s", got, want)
	}
}

func TestWrapUnwrap(t *testing.T) {
	raw := "http://202.119.81.112:8080/kcxxAction.do?method=kcdgView&jx02id=11123301"
	wrapped, err := Wrap(raw)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(wrapped, "https://webvpn.njust.edu.cn/http-8080/77726476706e69737468656265737421") {
		t.Fatalf("wrapped = %s", wrapped)
	}
	back, err := Unwrap(wrapped)
	if err != nil {
		t.Fatal(err)
	}
	if back != raw {
		t.Fatalf("unwrap = %s, want %s", back, raw)
	}
}

func TestIsSchoolHost(t *testing.T) {
	cases := map[string]bool{
		"bkjw.njust.edu.cn":   true,
		"njust.edu.cn":        true,
		"202.119.83.14":       true,
		"kcdg.njust.store":    false,
		"webvpn.njust.edu.cn": true,
		"example.com":         false,
	}
	for host, want := range cases {
		if got := IsSchoolHost(host); got != want {
			t.Fatalf("IsSchoolHost(%q) = %v, want %v", host, got, want)
		}
	}
}
