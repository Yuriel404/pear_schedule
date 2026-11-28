package wakeup

import (
	"crypto/md5"
	"crypto/rc4"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"math/rand"
	"sort"
	"strings"
	"time"
)

// 协议常量。全部来自对 WakeUp 6.1.70 的静态分析：
// 它们属于「APK 兼容值」，不是用户口令，也不是可调配置，改动任意一项请求都会失效。
const (
	// Magic 是 signA 明文与最终请求签名中的固定标记。
	Magic = "8&%d*"
	// SignAKey 是加密 signA 的固定 8 字节私有 DES 密钥。
	SignAKey = "@fG2SuLA"
	// KeySalt 是派生 RC4 请求密钥的固定盐。
	KeySalt = "@#AIjd83#@6B"

	antispamPath = "/pluto/app/antispam"
	confPath     = "/wakeup/app/conf"
	sharePath    = "/share_schedule/getv2"

	defaultAPIHost = "https://api.wakeup.fun"
)

var (
	errBadKey       = errors.New("wakeup: key must be 8 bytes")
	errBadCipherLen = errors.New("wakeup: ciphertext length must be a multiple of 8")
	errBadPadding   = errors.New("wakeup: invalid padding length")
	errBadHex       = errors.New("wakeup: invalid hex digit")
)

// MD5Hex 返回小写十六进制 MD5。
func MD5Hex(text string) string {
	sum := md5.Sum([]byte(text))
	return hex.EncodeToString(sum[:])
}

// MD5Upper 返回大写十六进制 MD5。
func MD5Upper(text string) string {
	return strings.ToUpper(MD5Hex(text))
}

// CUIDFromAndroidID 由 Android ID 派生 cuid。
func CUIDFromAndroidID(androidID string) string {
	return MD5Upper("com.baidu"+androidID) + "|0"
}

// ADIDFromAndroidID 由 Android ID 派生 adid（40 位小写十六进制）。
func ADIDFromAndroidID(androidID string) string {
	prefix := MD5Hex("alpha.beta" + androidID)
	return prefix + adidChecksum(prefix)
}

func adidChecksum(md5Text string) string {
	if len(md5Text) != 32 {
		return "00000000"
	}
	raw, err := hex.DecodeString(md5Text)
	if err != nil {
		return "00000000"
	}
	var words [4]uint32
	for i := 0; i < 4; i++ {
		words[i] = uint32(raw[i*4])<<24 | uint32(raw[i*4+1])<<16 |
			uint32(raw[i*4+2])<<8 | uint32(raw[i*4+3])
	}
	folded := words[0] ^ words[1] ^ words[2] ^ words[3]
	return fmt.Sprintf("%08x", folded)
}

// MakeSignA 生成 signA 与其明文。signatureMD5 是 APK 签名证书 DER 的 MD5（小写十六进制）。
func MakeSignA(cuid, signatureMD5, rand10 string) (string, string) {
	plain := Magic + "##" + rand10 + "##" + signatureMD5 + "##" + cuid
	cipher := DESEncrypt([]byte(plain), []byte(SignAKey))
	return NativeHexEncode(cipher, false), plain
}

// ParseSignA 解出 signA 明文中的各字段，用于自检。
func ParseSignA(signA string) (map[string]string, error) {
	raw, err := NativeHexDecode(signA)
	if err != nil {
		return nil, err
	}
	plain, err := DESDecrypt(raw, []byte(SignAKey))
	if err != nil {
		return nil, err
	}
	parts := strings.SplitN(string(plain), "##", 4)
	if len(parts) != 4 {
		return nil, fmt.Errorf("wakeup: unexpected signA plaintext %q", string(plain))
	}
	return map[string]string{
		"magic":     parts[0],
		"rand10":    parts[1],
		"appSigMD5": parts[2],
		"cuid":      parts[3],
		"plain":     string(plain),
	}, nil
}

// TokenFromSignB 用 rand10 派生密钥，从 signB 中取出 anti-spam token。
func TokenFromSignB(signB, rand10 string) (string, error) {
	if len(rand10) < 5 {
		return "", errors.New("wakeup: rand10 too short")
	}
	key := rand10[:5] + "#G4"
	raw, err := NativeHexDecode(signB)
	if err != nil {
		return "", err
	}
	plain, err := DESDecrypt(raw, []byte(key))
	if err != nil {
		return "", err
	}
	if len(plain) < 22 {
		return "", fmt.Errorf("wakeup: signB plaintext too short (%d bytes)", len(plain))
	}
	if string(plain[:10]) != rand10 {
		return "", errors.New("wakeup: signB rand10 mismatch")
	}
	return string(plain[12:22]), nil
}

// DeriveKey 派生请求体加密用的 RC4 密钥。
func DeriveKey(typeStr, token string) string {
	m0 := MD5Hex(KeySalt)
	m1 := MD5Hex(typeStr)
	m2 := MD5Hex("[" + token + "]@")
	if len(m2) < 32 {
		return ""
	}
	reversed := reverseString(m2[17:32]) + m2[15:17] + reverseString(m2[0:15])
	chars := []byte(m0 + m1 + reversed)
	for i := 0; i < 3; i++ {
		chars[i], chars[len(chars)-1-i] = chars[len(chars)-1-i], chars[i]
	}
	s := string(chars)
	out := []byte(s + MD5Hex(s))
	left, right := 0, len(out)-1
	for i := 0; i < 60; i++ {
		out[left], out[right] = out[right], out[left]
		left++
		right--
	}
	return string(out)
}

func reverseString(text string) string {
	runes := []rune(text)
	for i, j := 0, len(runes)-1; i < j; i, j = i+1, j-1 {
		runes[i], runes[j] = runes[j], runes[i]
	}
	return string(runes)
}

// Sign 计算最终请求签名。
func Sign(base64Params, token string) string {
	return MD5Hex(Magic + "[" + MD5Hex(token) + "]@" + base64Params)
}

// RC4Crypt 对称加解密。
func RC4Crypt(data []byte, key string) ([]byte, error) {
	cipher, err := rc4.NewCipher([]byte(key))
	if err != nil {
		return nil, err
	}
	out := make([]byte, len(data))
	cipher.XORKeyStream(out, data)
	return out, nil
}

// ANDQuote 复刻 Android 的 URLEncoder：空格用加号，其余非字母数字全部转义。
func ANDQuote(text string) string {
	var builder strings.Builder
	for i := 0; i < len(text); i++ {
		c := text[i]
		switch {
		case c == ' ':
			builder.WriteByte('+')
		case c == '-' || c == '_' || c == '.' || c == '*' ||
			(c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9'):
			builder.WriteByte(c)
		default:
			builder.WriteString("%")
			builder.WriteString(strings.ToUpper(hex.EncodeToString([]byte{c})))
		}
	}
	return builder.String()
}

// SignString 把参数按 key=value 拼接后排序，取名次与请求签名用的中间串。
func SignString(params [][2]string) string {
	lines := make([]string, 0, len(params))
	for _, item := range params {
		lines = append(lines, item[0]+"="+item[1])
	}
	sort.Strings(lines)
	return strings.Join(lines, "")
}

// CommonParams 复刻 APK 每次请求都带的公共参数，顺序与 APK 一致。
type CommonParams struct {
	Area         string
	ScreenSize   string
	CUID         string
	City         string
	ABIs         string
	Channel      string
	AppBit       string
	VersionCode  string
	DeviceID     string
	Token        string
	ADID         string
	Province     string
	PkgName      string
	AppID        string
	DownloadType string
	VersionName  string
	SDK          string
	Device       string
	Brand        string
	OperatorID   string
}

// List 按 APK 的固定顺序输出参数对。
func (p CommonParams) List() [][2]string {
	return [][2]string{
		{"area", p.Area},
		{"screensize", p.ScreenSize},
		{"cuid", p.CUID},
		{"os", "android"},
		{"city", p.City},
		{"abis", p.ABIs},
		{"channel", p.Channel},
		{"appBit", p.AppBit},
		{"vc", p.VersionCode},
		{"deviceId", p.DeviceID},
		{"token", p.Token},
		{"adid", p.ADID},
		{"province", p.Province},
		{"pkgName", p.PkgName},
		{"appId", p.AppID},
		{"download_type", p.DownloadType},
		{"vcname", p.VersionName},
		{"sdk", p.SDK},
		{"device", p.Device},
		{"brand", p.Brand},
		{"operatorid", p.OperatorID},
	}
}

func formEncode(items [][2]string) string {
	parts := make([]string, 0, len(items))
	for _, item := range items {
		parts = append(parts, item[0]+"="+ANDQuote(item[1]))
	}
	return strings.Join(parts, "&")
}

const randAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"

// GenerateRand10 生成一次性的 10 位随机串。
func GenerateRand10(rng *rand.Rand) string {
	var builder strings.Builder
	for i := 0; i < 10; i++ {
		builder.WriteByte(randAlphabet[rng.Intn(len(randAlphabet))])
	}
	return builder.String()
}

// BuildShareBody 构造 /share_schedule/getv2 的表单请求体。
func BuildShareBody(code, token string, versionCode int, params CommonParams, nt string, serverTime int64, kakorr int64, rng *rand.Rand) (body string, rc4Key string, sign string, err error) {
	rc4Key = DeriveKey(fmt.Sprintf("%d", versionCode), token)
	if rc4Key == "" {
		return "", "", "", errors.New("wakeup: derive key failed")
	}
	plainParams := "key=" + ANDQuote(code)
	encrypted, err := RC4Crypt([]byte(plainParams), rc4Key)
	if err != nil {
		return "", "", "", err
	}
	dataValue := base64.StdEncoding.EncodeToString(encrypted)

	common := params.List()
	signItems := make([][2]string, 0, len(common)+4)
	signItems = append(signItems, [2]string{"data", dataValue})
	signItems = append(signItems, common...)
	signItems = append(signItems,
		[2]string{"nt", nt},
		[2]string{"_t_", fmt.Sprintf("%d", serverTime)},
		[2]string{"kakorrhaphiophobia", fmt.Sprintf("%d", kakorr)},
	)
	joined := SignString(signItems)
	sign = Sign(base64.StdEncoding.EncodeToString([]byte(joined)), token)

	// APK 的 HttpCurrencyRequest.toString() 会输出 "?&data=..."，
	// 服务端看到的表单体因此带一个前导 '&'，必须保留。
	bodyItems := make([][2]string, 0, len(common)+2)
	bodyItems = append(bodyItems, [2]string{"data", dataValue})
	bodyItems = append(bodyItems, common...)
	bodyItems = append(bodyItems, [2]string{"nt", nt})
	body = "&" + formEncode(bodyItems)
	body += "&sign=" + sign + "&_t_=" + fmt.Sprintf("%d", serverTime) +
		"&kakorrhaphiophobia=" + fmt.Sprintf("%d", kakorr)
	return body, rc4Key, sign, nil
}

// BuildAntispamBody 构造 /pluto/app/antispam 的表单请求体。
func BuildAntispamBody(signA string, params CommonParams) string {
	items := append([][2]string{{"data", signA}}, params.List()...)
	return formEncode(items) + "&"
}

// BuildConfBody 构造 /wakeup/app/conf 的表单请求体，用于验证签名是否被接受。
func BuildConfBody(token string, params CommonParams, nt string, serverTime, kakorr int64) (string, string) {
	items := append([][2]string{}, params.List()...)
	items = append(items,
		[2]string{"nt", nt},
		[2]string{"_t_", fmt.Sprintf("%d", serverTime)},
		[2]string{"kakorrhaphiophobia", fmt.Sprintf("%d", kakorr)},
	)
	joined := SignString(items)
	base64Params := base64.StdEncoding.EncodeToString([]byte(joined))
	sign := Sign(base64Params, token)
	body := formEncode(append(params.List(), [2]string{"nt", nt}))
	body += "&sign=" + sign + "&_t_=" + fmt.Sprintf("%d", serverTime) +
		"&kakorrhaphiophobia=" + fmt.Sprintf("%d", kakorr)
	return body, sign
}

// NowMillis 供调用方统一取时间。
func NowMillis() int64 { return time.Now().UnixMilli() }
