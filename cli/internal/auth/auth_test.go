package auth

import (
	"encoding/base64"
	"strings"
	"testing"
)

func TestIsGraduateID(t *testing.T) {
	cases := map[string]bool{
		"9231031301": false,
		"JY91234567": false,
		"A91234567":  false,
		"9212345678": false,
		"2023010101": true,
		"6231031301": true,
		"":           false,
	}
	for id, want := range cases {
		if got := IsGraduateID(id); got != want {
			t.Fatalf("IsGraduateID(%q) = %v, want %v", id, got, want)
		}
	}
}

func TestEncryptPasswordShape(t *testing.T) {
	salt := "abcdefghijklmnop"
	out1, err := EncryptPassword("secret", salt)
	if err != nil {
		t.Fatalf("EncryptPassword: %v", err)
	}
	out2, err := EncryptPassword("secret", salt)
	if err != nil {
		t.Fatalf("EncryptPassword: %v", err)
	}
	if out1 == out2 {
		t.Fatal("两次加密结果不应相同（随机前缀/IV）")
	}
	raw, err := base64.StdEncoding.DecodeString(out1)
	if err != nil {
		t.Fatalf("输出不是标准 base64：%v", err)
	}
	// 明文 = 64 随机字符 + 密码，PKCS7 补到 16 的倍数。
	want := ((len("secret")+64)/16 + 1) * 16
	if len(raw) != want {
		t.Fatalf("密文长度 = %d, want %d", len(raw), want)
	}
	if _, err := EncryptPassword("secret", "short"); err == nil {
		t.Fatal("salt 长度不是 16 时应报错")
	}
	if strings.TrimSpace(out1) == "" {
		t.Fatal("empty ciphertext")
	}
}
