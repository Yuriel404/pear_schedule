package cli

import (
	"context"
	"fmt"
	"os"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/mentor"
	"njust-cli/internal/out"
	"njust-cli/internal/session"
	"njust-cli/internal/yjs"
)

func newMentorCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "mentor",
		Short: "导师信息：学院目录、名单、档案、师生互选",
		Long: "导师信息来自 App 同款镜像接口 njust-supervisor.njust.store（静态 JSON，无鉴权）。\n" +
			"「我的师生互选」来自研究生门户；也可用 --html 解析旧版名单/档案页。",
	}
	colleges := &cobra.Command{
		Use:   "colleges",
		Short: "列出导师目录里的学院",
		RunE:  runMentorColleges,
	}
	search := &cobra.Command{
		Use:   "search <姓名>",
		Short: "按姓名搜索导师",
		Args:  cobra.ExactArgs(1),
		RunE:  runMentorSearch,
	}
	roster := &cobra.Command{
		Use:   "roster [学院名或编号]",
		Short: "查看学院导师名单",
		RunE:  runMentorRoster,
	}
	roster.Flags().String("html", "", "解析本地保存的旧版名单页 HTML")
	roster.Flags().String("url", "", "--html 对应的页面地址（用于补全链接）")
	profile := &cobra.Command{
		Use:   "profile [档案 key / 姓名 / URL]",
		Short: "查看导师档案",
		RunE:  runMentorProfile,
	}
	profile.Flags().String("html", "", "解析本地保存的旧版导师档案 HTML")
	my := &cobra.Command{
		Use:   "my",
		Short: "查看我的师生互选信息（研究生账号）",
		RunE:  runMentorMy,
	}
	cmd.AddCommand(colleges, search, roster, profile, my)
	return cmd
}

func runMentorColleges(cmd *cobra.Command, args []string) error {
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	index, err := mentor.FetchIndex(ctx)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "MENTOR_INDEX_FAILED", err, "获取导师目录失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), index.Colleges, nil, map[string]any{"generatedAt": index.GeneratedAt})
	}
	fmt.Fprintf(out.Stdout, "研究生导师目录：%d 个学院，%d 位导师\n\n", len(index.Colleges), len(index.People))
	table := &out.Table{Headers: []string{"学院", "学科", "导师", "编号"}}
	for _, college := range index.Colleges {
		table.Rows = append(table.Rows, []string{college.Name, fmt.Sprintf("%d", college.Disciplines), fmt.Sprintf("%d", college.Supervisors), college.Yxsh})
	}
	out.PrintTable(table)
	fmt.Fprintln(out.Stdout, out.Dim("提示：用 mentor roster <学院> 看名单，mentor search <姓名> 查导师。"))
	return nil
}

func runMentorSearch(cmd *cobra.Command, args []string) error {
	name := strings.TrimSpace(args[0])
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	index, err := mentor.FetchIndex(ctx)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "MENTOR_INDEX_FAILED", err, "获取导师索引失败：%v", err)
	}
	people := mentor.FindPeople(index, name)
	if len(people) == 0 {
		return out.DataErr("没有找到姓名包含「%s」的导师", name)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), people, nil, nil)
	}
	table := &out.Table{Headers: []string{"姓名", "学院", "学科", "类型", "档案 key"}}
	for _, person := range people {
		role := "硕导"
		if person.Doctoral {
			role = "博导"
		}
		table.Rows = append(table.Rows, []string{person.Name, person.College, person.Discipline, role, person.Key})
	}
	out.PrintTable(table)
	fmt.Fprintln(out.Stdout, out.Dim("提示：mentor profile <key 或姓名> 查看档案。"))
	return nil
}

func runMentorRoster(cmd *cobra.Command, args []string) error {
	htmlPath, _ := cmd.Flags().GetString("html")
	if htmlPath != "" {
		pageURL, _ := cmd.Flags().GetString("url")
		body, err := os.ReadFile(htmlPath)
		if err != nil {
			return out.Wrap(out.ExitIO, "READ_FAILED", err, "读取 %s 失败：%v", htmlPath, err)
		}
		if pageURL == "" {
			pageURL = "https://gsmis.njust.edu.cn/open/DsDir_View.aspx"
		}
		roster, err := mentor.ParseRoster(body, pageURL)
		if err != nil {
			return out.Wrap(out.ExitData, "MENTOR_PARSE_FAILED", err, "解析导师名单失败：%v", err)
		}
		return printMentorRosterHTML(cmd, roster)
	}
	if len(args) == 0 {
		return out.Usage("请提供学院名或编号；可先运行 njust-cli mentor colleges")
	}
	target := strings.TrimSpace(args[0])
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	index, err := mentor.FetchIndex(ctx)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "MENTOR_INDEX_FAILED", err, "获取导师索引失败：%v", err)
	}
	college, ok := mentor.FindCollege(index, target)
	if !ok {
		return out.DataErr("导师目录里没有找到学院「%s」；可运行 njust-cli mentor colleges", target)
	}
	roster, err := mentor.FetchRoster(ctx, college.Yxsh)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "MENTOR_ROSTER_FAILED", err, "获取导师名单失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), roster, nil, nil)
	}
	total := 0
	for _, discipline := range roster.Disciplines {
		total += len(discipline.Supervisors)
	}
	fmt.Fprintf(out.Stdout, "%s（%s）：%d 个学科方向，%d 位导师\n", roster.Name, roster.Yxsh, len(roster.Disciplines), total)
	for _, discipline := range roster.Disciplines {
		fmt.Fprintf(out.Stdout, "\n%s / %s（%d 人）\n", discipline.Department, discipline.Discipline, len(discipline.Supervisors))
		for _, supervisor := range discipline.Supervisors {
			role := "硕导"
			if supervisor.Doctoral {
				role = "博导"
			}
			line := "  " + role + " " + supervisor.Name
			if supervisor.Key != "" {
				line += "  key=" + supervisor.Key
			}
			fmt.Fprintln(out.Stdout, line)
		}
	}
	return nil
}

func runMentorProfile(cmd *cobra.Command, args []string) error {
	htmlPath, _ := cmd.Flags().GetString("html")
	if htmlPath != "" {
		body, err := os.ReadFile(htmlPath)
		if err != nil {
			return out.Wrap(out.ExitIO, "READ_FAILED", err, "读取 %s 失败：%v", htmlPath, err)
		}
		profile, err := mentor.ParseProfile(body)
		if err != nil {
			return out.Wrap(out.ExitData, "MENTOR_PARSE_FAILED", err, "解析导师档案失败：%v", err)
		}
		return printMentorProfile(cmd, &profile)
	}
	if len(args) == 0 {
		return out.Usage("请提供档案 key、导师姓名或档案 URL")
	}
	target := strings.TrimSpace(args[0])
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	key := ""
	switch {
	case strings.HasPrefix(target, "http://") || strings.HasPrefix(target, "https://"):
		key = mentor.ProfileKeyFromURL(target)
	case mentor.LooksLikeProfileKey(target):
		key = target
	}
	if key == "" {
		index, err := mentor.FetchIndex(ctx)
		if err != nil {
			return out.Wrap(out.ExitUnavailable, "MENTOR_INDEX_FAILED", err, "获取导师索引失败：%v", err)
		}
		people := mentor.FindPeople(index, target)
		if len(people) == 0 {
			return out.DataErr("没有找到导师「%s」；可先运行 njust-cli mentor search %s", target, target)
		}
		if len(people) > 1 {
			table := &out.Table{Headers: []string{"姓名", "学院", "学科", "key"}}
			for _, person := range people {
				table.Rows = append(table.Rows, []string{person.Name, person.College, person.Discipline, person.Key})
			}
			fmt.Fprintf(out.Stdout, "找到 %d 位同名/相近导师，请用 key 指定：\n\n", len(people))
			out.PrintTable(table)
			return nil
		}
		key = people[0].Key
		if key == "" {
			return out.DataErr("导师「%s」的档案尚未镜像；可用原页 %s 查看", target, people[0].URL)
		}
	}
	profile, err := mentor.FetchProfile(ctx, key)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "MENTOR_PROFILE_FAILED", err, "获取导师档案失败：%v", err)
	}
	return printMentorProfile(cmd, profile)
}

func runMentorMy(cmd *cobra.Command, args []string) error {
	if !app.Config.Graduate {
		return out.New(out.ExitNoInput, "MENTOR_GRADUATE_ONLY", "师生互选信息仅研究生账号可用").WithHints("用研究生账号 njust-cli login 后再试")
	}
	sess, err := session.Load(app.Paths.SessionPath())
	if err != nil || len(sess.Cookies) == 0 {
		return out.AuthRequired("还没有登录").WithHints("运行 njust-cli login")
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	client := yjs.New(jar, app.Config.StudentID)
	if err := client.Discover(ctx); err != nil {
		return mapGraduateError(err)
	}
	selection, err := client.FetchMentorSelection(ctx)
	if err != nil {
		return mapGraduateError(err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), selection, nil, nil)
	}
	if selection.Window != "" {
		fmt.Fprintf(out.Stdout, "互选时间：%s\n\n", selection.Window)
	}
	if len(selection.Entries) == 0 {
		fmt.Fprintln(out.Stdout, out.Yellow("暂无师生互选记录。"))
		return nil
	}
	table := &out.Table{Headers: []string{"导师", "研究方向", "志愿", "导师接受", "终选导师", "安排方式"}}
	for _, entry := range selection.Entries {
		table.Rows = append(table.Rows, []string{entry.Mentor, entry.ResearchArea, entry.Preference, entry.Accepted, entry.FinalMentor, entry.Arrangement})
	}
	out.PrintTable(table)
	if chosen := selection.ChosenMentor(); chosen != "" {
		fmt.Fprintf(out.Stdout, "\n当前导师：%s\n", out.Bold(chosen))
	}
	return nil
}

func printMentorRosterHTML(cmd *cobra.Command, roster []mentor.Discipline) error {
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), roster, nil, nil)
	}
	total := 0
	for _, discipline := range roster {
		total += len(discipline.Supervisors)
	}
	fmt.Fprintf(out.Stdout, "导师名单：%d 个学科方向，%d 位导师\n", len(roster), total)
	for _, discipline := range roster {
		fmt.Fprintf(out.Stdout, "\n%s / %s（%d 人）\n", discipline.Department, discipline.Discipline, len(discipline.Supervisors))
		for _, supervisor := range discipline.Supervisors {
			role := "硕导"
			if supervisor.Doctoral {
				role = "博导"
			}
			fmt.Fprintf(out.Stdout, "  %s %s  %s\n", role, supervisor.Name, out.Dim(supervisor.URL))
		}
	}
	return nil
}

func printMentorProfile(cmd *cobra.Command, profile *mentor.Profile) error {
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), profile, nil, nil)
	}
	if profile.Name != "" {
		fmt.Fprintf(out.Stdout, "%s 导师档案\n", out.Bold(profile.Name))
	} else {
		fmt.Fprintln(out.Stdout, "导师档案")
	}
	meta := make([]string, 0, 3)
	if profile.College != "" {
		meta = append(meta, "学院："+profile.College)
	}
	if profile.Discipline != "" {
		meta = append(meta, "学科："+profile.Discipline)
	}
	if profile.Doctoral {
		meta = append(meta, "博导")
	}
	if profile.UpdatedAt != "" {
		meta = append(meta, "更新："+profile.UpdatedAt)
	}
	if len(meta) > 0 {
		fmt.Fprintln(out.Stdout, strings.Join(meta, "  "))
	}
	if profile.PhotoURL != "" {
		fmt.Fprintln(out.Stdout, "照片："+profile.PhotoURL)
	}
	for _, section := range profile.Sections {
		if section.Caption != "" {
			fmt.Fprintf(out.Stdout, "\n[%s]\n", section.Caption)
		}
		for _, field := range section.Fields {
			fmt.Fprintf(out.Stdout, "  %s：%s\n", field.Label, field.Value)
		}
		for _, row := range section.Items {
			fmt.Fprintf(out.Stdout, "  %s\n", strings.Join(row, "  "))
		}
	}
	if profile.SourceURL != "" {
		fmt.Fprintf(out.Stdout, "\n源页面：%s\n", profile.SourceURL)
	}
	return nil
}
