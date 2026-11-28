package wakeup

// WakeUp 服务端接口客户端。
//
// 只做三件事：拿 anti-spam token、用口令换取加密课表、解密课表。
// 调用方给出分享口令，拿回 shareData 原文，不接触任何底层签名细节。

import (
	"bytes"
	"compress/flate"
	"compress/gzip"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/rand"
	"net/http"
	"strings"
	"time"
)

// AppInfo 是 APK 的固定特征值。它们必须与用户实际安装的 WakeUp 版本匹配，
// 否则服务端会拒签。更新方法见 docs/分享码协议与后端设计.md。
type AppInfo struct {
	Package      string
	VersionName  string
	VersionCode  int
	Channel      string
	PublicToken  string
	SignatureMD5 string
}

// DeviceInfo 是设备特征值。androidID 必须是曾经登录过 WakeUp 的设备标识，
// 服务端目前不校验，但非法值随时可能被拒。
type DeviceInfo struct {
	AndroidID  string
	CUID       string
	ADID       string
	SDK        string
	Model      string
	Brand      string
	ScreenSize string
	ABIs       string
	AppBit     string
}

// DefaultApp 是 WakeUp 6.1.70 的特征值，由 APK 静态提取得到。
func DefaultApp() AppInfo {
	return AppInfo{
		Package:      "com.suda.yzune.wakeupschedule",
		VersionName:  "6.1.70",
		VersionCode:  450,
		Channel:      "100271a",
		PublicToken:  "1_XPXQH3c5HRPtFHkSwi3sCCURmT25QfxM",
		SignatureMD5: "318c6d4f74655d4f032fb0466bcfdfbc",
	}
}

// DefaultDevice 用全零 Android ID 派生，社区实测可用。
func DefaultDevice(androidID string) DeviceInfo {
	if androidID == "" {
		androidID = "0000000000000000"
	}
	return DeviceInfo{
		AndroidID:  androidID,
		CUID:       CUIDFromAndroidID(androidID),
		ADID:       ADIDFromAndroidID(androidID),
		SDK:        "35",
		Model:      "Pixel 7",
		Brand:      "google",
		ScreenSize: "1080x2400",
		ABIs:       "arm64-v8a",
		AppBit:     "64",
	}
}

// Client 负责与 WakeUp 服务端通信。
type Client struct {
	HTTP         *http.Client
	APIHost      string
	AntispamHost string
	App          AppInfo
	Device       DeviceInfo
	Rand         *rand.Rand
}

// NewClient 构造带超时的客户端。
func NewClient(timeout time.Duration) *Client {
	return &Client{
		HTTP:         &http.Client{Timeout: timeout},
		APIHost:      defaultAPIHost,
		AntispamHost: defaultAPIHost,
		App:          DefaultApp(),
		Device:       DefaultDevice(""),
		Rand:         rand.New(rand.NewSource(time.Now().UnixNano())),
	}
}

// Error 表示 WakeUp 服务端返回的业务错误。
type Error struct {
	Code int
	Text string
}

func (e *Error) Error() string {
	return fmt.Sprintf("wakeup: errNo=%d %s", e.Code, e.Text)
}

// ErrCodeExpired 表示分享口令已失效（30 分钟有效期已过或被撤回）。
var ErrCodeExpired = errors.New("wakeup: share code expired or not found")

func (c *Client) commonParams() CommonParams {
	return CommonParams{
		ScreenSize:   c.Device.ScreenSize,
		CUID:         c.Device.CUID,
		ABIs:         c.Device.ABIs,
		Channel:      c.App.Channel,
		AppBit:       c.Device.AppBit,
		VersionCode:  fmt.Sprintf("%d", c.App.VersionCode),
		Token:        c.App.PublicToken,
		ADID:         c.Device.ADID,
		PkgName:      c.App.Package,
		AppID:        "wakeup",
		DownloadType: "1",
		VersionName:  c.App.VersionName,
		SDK:          c.Device.SDK,
		Device:       c.Device.Model,
		Brand:        c.Device.Brand,
	}
}

func (c *Client) post(url, body string) ([]byte, error) {
	req, err := http.NewRequest(http.MethodPost, url, bytes.NewReader([]byte(body)))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
	// 注意：一旦手动设置 Accept-Encoding，net/http 就不再做自动解压，
	// 因此下面必须自己按 Content-Encoding 解压。这里也不声明 br，
	// 避免收到标准库无法解码的压缩格式。
	req.Header.Set("Accept-Encoding", "gzip, deflate")
	req.Header.Set("na__zyb_source__", "wakeup")
	if c.Device.CUID != "" {
		req.Header.Set("zyb-cuid", c.Device.CUID)
	}
	if c.Device.ADID != "" {
		req.Header.Set("zyb-adid", c.Device.ADID)
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return nil, err
	}
	defer func() { _ = resp.Body.Close() }()
	reader, err := decompressBody(resp)
	if err != nil {
		return nil, err
	}
	payload, err := io.ReadAll(io.LimitReader(reader, 4<<20))
	if err != nil {
		return nil, err
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("wakeup: http %d from %s", resp.StatusCode, url)
	}
	return payload, nil
}

// decompressBody 按响应头选择解压器。
func decompressBody(resp *http.Response) (io.Reader, error) {
	switch strings.ToLower(strings.TrimSpace(resp.Header.Get("Content-Encoding"))) {
	case "gzip":
		reader, err := gzip.NewReader(resp.Body)
		if err != nil {
			return nil, fmt.Errorf("wakeup: gzip 解压失败: %w", err)
		}
		return reader, nil
	case "deflate":
		return flate.NewReader(resp.Body), nil
	default:
		return resp.Body, nil
	}
}

// Token 取一次 anti-spam token。
func (c *Client) Token() (string, error) {
	rand10 := GenerateRand10(c.Rand)
	signA, _ := MakeSignA(c.Device.CUID, c.App.SignatureMD5, rand10)
	body := BuildAntispamBody(signA, c.commonParams())
	url := strings.TrimRight(c.AntispamHost, "/") + antispamPath
	raw, err := c.post(url, body)
	if err != nil {
		return "", err
	}
	var payload struct {
		ErrNo  int             `json:"errNo"`
		ErrStr string          `json:"errstr"`
		Data   json.RawMessage `json:"data"`
		Result *struct {
			Data json.RawMessage `json:"data"`
		} `json:"result"`
	}
	if err := json.Unmarshal(raw, &payload); err != nil {
		return "", fmt.Errorf("wakeup: antispam response is not JSON: %w", err)
	}
	signB := ""
	var text string
	if json.Unmarshal(payload.Data, &text) == nil && text != "" {
		signB = text
	} else if len(payload.Data) > 0 {
		var nested struct {
			Data string `json:"data"`
		}
		if json.Unmarshal(payload.Data, &nested) == nil && nested.Data != "" {
			signB = nested.Data
		}
	}
	if signB == "" && payload.Result != nil {
		if json.Unmarshal(payload.Result.Data, &text) == nil && text != "" {
			signB = text
		}
	}
	if signB == "" {
		return "", fmt.Errorf("wakeup: antispam response has no signB: %s", truncate(string(raw), 300))
	}
	return TokenFromSignB(signB, rand10)
}

// Import 用分享口令换取课表原文。
//
// 返回的 shareData 是 WakeUp 的多段文本格式，交由 ParseShareData 解析。
func (c *Client) Import(code string) (string, error) {
	code = strings.ToLower(strings.TrimSpace(code))
	if len(code) != 32 || !isHex(code) {
		return "", errors.New("wakeup: share code must be 32 hex characters")
	}
	token, err := c.Token()
	if err != nil {
		return "", err
	}
	now := time.Now().Unix()
	body, rc4Key, _, err := BuildShareBody(
		code, token, c.App.VersionCode, c.commonParams(), "wifi",
		now, time.Now().UnixNano()/int64(time.Millisecond), c.Rand)
	if err != nil {
		return "", err
	}
	url := strings.TrimRight(c.APIHost, "/") + sharePath
	raw, err := c.post(url, body)
	if err != nil {
		return "", err
	}
	var payload struct {
		ErrNo  int             `json:"errNo"`
		ErrStr string          `json:"errstr"`
		Data   json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal(raw, &payload); err != nil {
		return "", fmt.Errorf("wakeup: share response is not JSON: %w", err)
	}
	if payload.ErrNo != 0 {
		if strings.Contains(payload.ErrStr, "失效") || strings.Contains(payload.ErrStr, "过期") ||
			strings.Contains(payload.ErrStr, "不存在") {
			return "", ErrCodeExpired
		}
		return "", &Error{Code: payload.ErrNo, Text: payload.ErrStr}
	}
	encrypted := ""
	if json.Unmarshal(payload.Data, &encrypted) != nil || encrypted == "" {
		var nested struct {
			Data string `json:"data"`
		}
		if json.Unmarshal(payload.Data, &nested) == nil {
			encrypted = nested.Data
		}
	}
	if encrypted == "" {
		return "", fmt.Errorf("wakeup: share response has no data: %s", truncate(string(raw), 300))
	}
	decoded, err := base64Decode(encrypted)
	if err != nil {
		return "", fmt.Errorf("wakeup: share data is not base64: %w", err)
	}
	plain, err := RC4Crypt(decoded, rc4Key)
	if err != nil {
		return "", err
	}
	var outer struct {
		ShareData string `json:"shareData"`
	}
	if err := json.Unmarshal(plain, &outer); err != nil || outer.ShareData == "" {
		// 少数返回直接就是 shareData 原文。
		if strings.Contains(string(plain), "courseLen") {
			return string(plain), nil
		}
		return "", fmt.Errorf("wakeup: decrypted payload has no shareData: %s", truncate(string(plain), 300))
	}
	return outer.ShareData, nil
}

func isHex(text string) bool {
	for i := 0; i < len(text); i++ {
		c := text[i]
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}

func truncate(text string, limit int) string {
	if len(text) <= limit {
		return text
	}
	return text[:limit] + "..."
}

func base64Decode(text string) ([]byte, error) {
	text = strings.TrimSpace(text)
	if decoded, err := base64.StdEncoding.DecodeString(text); err == nil {
		return decoded, nil
	}
	return base64.RawStdEncoding.DecodeString(text)
}
