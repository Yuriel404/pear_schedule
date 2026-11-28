package wakeup

import (
	"encoding/base64"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
	"time"
)

type vectorFile struct {
	APK struct {
		Package      string `json:"package"`
		VersionName  string `json:"version_name"`
		VersionCode  int    `json:"version_code"`
		Channel      string `json:"channel"`
		Token        string `json:"token"`
		SignatureMD5 string `json:"signature_md5"`
	} `json:"apk"`
	Device struct {
		AndroidID string `json:"android_id"`
		CUID      string `json:"cuid"`
		ADID      string `json:"adid"`
	} `json:"device"`
	SignAPlain         string `json:"sign_a_plain"`
	SignA              string `json:"sign_a"`
	SignB              string `json:"sign_b"`
	Token              string `json:"token"`
	ShareEncryptedData string `json:"share_encrypted_data"`
	ShareRequestSign   string `json:"share_request_sign"`
}

func loadVectors(t *testing.T) vectorFile {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join("testdata", "vectors.json"))
	if err != nil {
		t.Fatalf("读取向量失败：%v", err)
	}
	var vectors vectorFile
	if err := json.Unmarshal(raw, &vectors); err != nil {
		t.Fatalf("解析向量失败：%v", err)
	}
	return vectors
}

func TestIdentifierDerivation(t *testing.T) {
	vectors := loadVectors(t)
	if got := CUIDFromAndroidID(vectors.Device.AndroidID); got != vectors.Device.CUID {
		t.Fatalf("cuid 不一致：%s != %s", got, vectors.Device.CUID)
	}
	if got := ADIDFromAndroidID(vectors.Device.AndroidID); got != vectors.Device.ADID {
		t.Fatalf("adid 不一致：%s != %s", got, vectors.Device.ADID)
	}
}

func TestSignA(t *testing.T) {
	vectors := loadVectors(t)
	rand10 := "4QuCPrWrZ5"
	want := vectors.SignAPlain
	got, plain := MakeSignA(vectors.Device.CUID, vectors.APK.SignatureMD5, rand10)
	if plain != want {
		t.Fatalf("signA 明文不一致：\n got %s\nwant %s", plain, want)
	}
	_ = got
	// 用同一组参数重新加密，结果必须与实测的 sign_a 逐字节一致。
	if got != vectors.SignA {
		t.Fatalf("signA 密文不一致：\n got %s\nwant %s", got, vectors.SignA)
	}
	parsed, err := ParseSignA(got)
	if err != nil {
		t.Fatalf("解析 signA 失败：%v", err)
	}
	if parsed["rand10"] != rand10 || parsed["cuid"] != vectors.Device.CUID {
		t.Fatalf("signA 字段不正确：%+v", parsed)
	}
	if parsed["magic"] != Magic {
		t.Fatalf("magic 不正确：%s", parsed["magic"])
	}
}

func TestTokenFromSignB(t *testing.T) {
	vectors := loadVectors(t)
	token, err := TokenFromSignB(vectors.SignB, "4QuCPrWrZ5")
	if err != nil {
		t.Fatalf("解析 signB 失败：%v", err)
	}
	if token != vectors.Token {
		t.Fatalf("token 不一致：%s != %s", token, vectors.Token)
	}
}

func TestDeriveKeyAndEncrypt(t *testing.T) {
	vectors := loadVectors(t)
	key := DeriveKey("450", vectors.Token)
	want := "24e0b970ab5c523372684fe704634a236a5174bd2f799e54a14f5c5f4514d4d96748ede2ea6e77349e45a85dc0958f5f31cd22941af1d9898bc5ba70303e7747"
	if key != want {
		t.Fatalf("RC4 密钥不一致：\n got %s\nwant %s", key, want)
	}
	encrypted, err := RC4Crypt([]byte("key="+ANDQuote("73fba7df4bd14c9c9ffca51793cf24d1")), key)
	if err != nil {
		t.Fatalf("加密失败：%v", err)
	}
	if got := base64.StdEncoding.EncodeToString(encrypted); got != vectors.ShareEncryptedData {
		t.Fatalf("口令密文不一致：\n got %s\nwant %s", got, vectors.ShareEncryptedData)
	}
}

func TestDESRoundTrip(t *testing.T) {
	key := []byte(SignAKey)
	for _, plain := range []string{"", "a", "12345678", "WakeUp 私有 DES 往返测试"} {
		cipher := DESEncrypt([]byte(plain), key)
		if len(cipher)%8 != 0 {
			t.Fatalf("密文长度不是 8 的倍数：%d", len(cipher))
		}
		back, err := DESDecrypt(cipher, key)
		if err != nil {
			t.Fatalf("解密失败：%v", err)
		}
		if string(back) != plain {
			t.Fatalf("往返不一致：%q != %q", string(back), plain)
		}
	}
}

func TestParseShareData(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join("testdata", "share_sample.txt"))
	if err != nil {
		t.Fatalf("读取样例失败：%v", err)
	}
	parsed, err := ParseShareData(string(raw))
	if err != nil {
		t.Fatalf("解析失败：%v", err)
	}
	if len(parsed.Courses) != 12 {
		t.Fatalf("课程数不正确：%d", len(parsed.Courses))
	}
	if len(parsed.Blocks) != 31 {
		t.Fatalf("课程块数不正确：%d", len(parsed.Blocks))
	}
	payload, err := parsed.ToPayload()
	if err != nil {
		t.Fatalf("转换失败：%v", err)
	}
	if payload.School != "南京理工大学" {
		t.Fatalf("学校不正确：%s", payload.School)
	}
	if payload.SemesterStart != "2026-08-31" {
		t.Fatalf("开学日期不正确：%s", payload.SemesterStart)
	}
	if len(payload.Courses) == 0 || len(payload.Courses) >= len(parsed.Blocks) {
		t.Fatalf("课程块未被合并：%d", len(payload.Courses))
	}

	// 控制工程基础【英】共 4 个课程块：周一 1-2 节 7-16 周、周四 1-2 节 7-11 周与
	// 13-16 周、周三 7-8 节 13 周。周四两条时段相同，合并后应为 3 条。
	found := 0
	for _, course := range payload.Courses {
		if course.Title != "控制工程基础【英】" {
			continue
		}
		found++
		if course.Teacher != "向峥嵘" || course.Location != "II-218" {
			t.Fatalf("教师或教室不正确：%+v", course)
		}
		if course.DayIndex == 0 && course.StartSection == 1 {
			if course.SectionCount != 2 {
				t.Fatalf("节数不正确：%+v", course)
			}
			want := []int{7, 8, 9, 10, 11, 12, 13, 14, 15, 16}
			if len(course.Weeks) != len(want) {
				t.Fatalf("周次数量不正确：%v", course.Weeks)
			}
			for index, week := range want {
				if course.Weeks[index] != week {
					t.Fatalf("周次不正确：%v", course.Weeks)
				}
			}
		}
	}
	if found != 3 {
		t.Fatalf("控制工程基础的时段数不正确：%d", found)
	}
	thursday := 0
	for _, course := range payload.Courses {
		if course.Title == "控制工程基础【英】" && course.DayIndex == 3 && course.StartSection == 1 {
			thursday = len(course.Weeks)
		}
	}
	if thursday != 9 {
		t.Fatalf("周四时段未按周次合并：%d 周", thursday)
	}

	if payload.MaxWeek != 20 {
		t.Fatalf("最大周次不正确：%d", payload.MaxWeek)
	}
	if len(payload.SectionTimes) == 0 || payload.SectionTimes[0].Start != "08:00" {
		t.Fatalf("节次时间不正确：%+v", payload.SectionTimes)
	}
}

func TestParseRejectsShortPayload(t *testing.T) {
	if _, err := ParseShareData("{\"courseLen\":50}\n[]"); err == nil {
		t.Fatal("段数不足时应报错")
	}
}

func TestClientRejectsBadCode(t *testing.T) {
	client := NewClient(time.Second)
	if _, err := client.Import("not-a-code"); err == nil {
		t.Fatal("非法分享码应被拒绝")
	}
}
