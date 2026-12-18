package jwc

import "testing"

func TestExtractJx02ID(t *testing.T) {
	cases := map[string]string{
		"https://webvpn.njust.edu.cn/http-8080/7772abc/kcxxAction.do?method=kcdgView&jx02id=11123301": "11123301",
		"http://202.119.81.112:8080/kcxxAction.do?jx02id=ABC%2D1":                                     "ABC-1",
		"https://kcdg.njust.store/json/11123301.json":                                                 "",
		"": "",
	}
	for source, want := range cases {
		if got := ExtractJx02ID(source); got != want {
			t.Fatalf("ExtractJx02ID(%q) = %q, want %q", source, got, want)
		}
	}
}
