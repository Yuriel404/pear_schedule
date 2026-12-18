package jwc

import (
	"bytes"
	"context"
	"fmt"
	"net/url"
	"regexp"
	"strings"
	"time"

	"njust-cli/internal/parse"
	"njust-cli/internal/webvpn"
)

// ExtractJx02ID 从镜像 source 地址里提取官方大纲内部 ID（jx02id）。
func ExtractJx02ID(source string) string {
	source = strings.TrimSpace(source)
	if source == "" {
		return ""
	}
	if u, err := url.Parse(source); err == nil {
		if id := strings.TrimSpace(u.Query().Get("jx02id")); id != "" {
			return id
		}
	}
	m := regexp.MustCompile(`(?:[?&])jx02id=([^&]+)`).FindStringSubmatch(source)
	if m == nil {
		return ""
	}
	if decoded, err := url.QueryUnescape(m[1]); err == nil {
		return strings.TrimSpace(decoded)
	}
	return strings.TrimSpace(m[1])
}

// OfficialOutline 通过 WebVPN 课程总库读取官方完整大纲。
//
// 先用镜像 JSON 里的 source 取 jx02id；镜像没收录（或没有 source）时返回明确
// 错误，由调用方继续展示镜像内容。
func (c *Client) OfficialOutline(ctx context.Context, code string) (*parse.OfficialCourseOutline, error) {
	mirror, err := c.CourseOutlineMirror(ctx, code)
	if err != nil {
		return nil, fmt.Errorf("读取大纲镜像失败：%w", err)
	}
	jx02id := ExtractJx02ID(mirror.Source)
	if jx02id == "" {
		return nil, fmt.Errorf("镜像里没有该课程的官方源地址（jx02id），无法打开官方大纲")
	}
	if c.HTTP == nil || c.HTTP.Jar == nil {
		return nil, fmt.Errorf("缺少登录会话，无法打开官方大纲")
	}
	client := webvpn.New(c.HTTP.Jar)
	source := strings.TrimSpace(mirror.Source)
	// 快路径：镜像 source 本身就是 WebVPN 包装地址，门票有效时可直接取正文。
	if source != "" {
		if body, _, err := client.Get(ctx, source, "https://"+webvpn.HomeHost+"/"); err == nil && looksLikeOfficialOutline(body) {
			if outline, err := parse.ParseOfficialCourseOutlineHTML(body, code); err == nil {
				outline.SourceURL = source
				return outline, nil
			}
		}
	}
	var body []byte
	var lastErr error
	for attempt := 0; attempt < 2; attempt++ {
		body, lastErr = client.FetchOfficialOutline(ctx, jx02id)
		if lastErr == nil {
			break
		}
		// 课程总库偶发「登录后过长时间没有操作」：换一个新客户端重走一次
		// 换票 + 总库入口，第二次通常就能建立 8080 专网会话。
		time.Sleep(400 * time.Millisecond)
		client = webvpn.New(c.HTTP.Jar)
	}
	if lastErr != nil {
		return nil, lastErr
	}
	outline, err := parse.ParseOfficialCourseOutlineHTML(body, code)
	if err != nil {
		return nil, err
	}
	outline.SourceURL = "https://webvpn.njust.edu.cn/http-8080/77726476706e69737468656265737421" +
		"a2a713d27661311e2659c7fdc907/kcxxAction.do?method=kcdgView&jx02id=" + url.QueryEscape(jx02id)
	return outline, nil
}

func looksLikeOfficialOutline(body []byte) bool {
	return bytes.Contains(body, []byte("课程大纲查看")) &&
		bytes.Contains(body, []byte(`name="kcbh"`)) &&
		bytes.Contains(body, []byte(`name="kcmc"`))
}
