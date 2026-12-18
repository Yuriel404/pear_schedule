package cli

import (
	"context"
	"time"

	"njust-cli/internal/out"
	"njust-cli/internal/session"
	"njust-cli/internal/yjs"
)

// refreshGraduateScores 刷新研究生成绩缓存。
func refreshGraduateScores(sess *session.Data) error {
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	client := yjs.New(jar, app.Config.StudentID)
	if err := client.Discover(ctx); err != nil {
		return mapGraduateError(err)
	}
	scores, err := client.FetchScores(ctx)
	if err != nil {
		return mapGraduateError(err)
	}
	if err := app.Paths.SaveScores(scores); err != nil {
		return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存成绩缓存失败：%v", err)
	}
	return nil
}
