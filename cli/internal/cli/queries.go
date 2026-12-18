package cli

import (
	"context"
	"fmt"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/jwc"
	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/week"
)

func newTeacherCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "teacher <姓名>",
		Short: "查询教师课表",
		Long:  "按教师姓名查询本学期课表。教师目录在教务系统内一次拉取，姓名支持部分匹配。\n首次查询较慢，之后同一进程内复用。",
		Args:  cobra.ExactArgs(1),
		RunE:  runTeacher,
	}
	cmd.Flags().String("term", "", "学期（默认当前学期）")
	cmd.Flags().Bool("list", false, "只列出匹配到的教师，不查课表")
	return cmd
}

func runTeacher(cmd *cobra.Command, args []string) error {
	if app.Config.Graduate {
		return out.New(out.ExitNoInput, "GRADUATE_QUERY_UNSUPPORTED", "研究生账号暂不支持教师课表查询").WithHints("研究生门户没有教师课表入口")
	}
	sess, err := mustSession()
	if err != nil {
		return err
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	client := jwc.New(jar)
	teachers, _, err := client.TeacherDirectory(ctx)
	if err != nil {
		return mapJwcError(err)
	}
	keyword := strings.TrimSpace(args[0])
	var matches []int
	for i, teacher := range teachers {
		if strings.Contains(teacher.Name, keyword) || (len(keyword) >= 8 && strings.Contains(teacher.ID, keyword)) {
			matches = append(matches, i)
		}
	}
	if len(matches) == 0 {
		return out.New(out.ExitNoInput, "TEACHER_NOT_FOUND", "没有找到姓名包含「%s」的教师", keyword).
			WithHints("教师目录每学期可能变化，可先到教务系统教师课表页确认")
	}
	listOnly, _ := cmd.Flags().GetBool("list")
	if listOnly || len(matches) > 1 {
		t := &out.Table{Headers: []string{"姓名", "院系", "教师ID"}}
		for _, idx := range matches {
			t.Rows = append(t.Rows, []string{teachers[idx].Name, teachers[idx].Department, teachers[idx].ID})
		}
		if out.JSONMode {
			rows := make([]map[string]string, 0, len(matches))
			for _, idx := range matches {
				rows = append(rows, map[string]string{"name": teachers[idx].Name, "department": teachers[idx].Department, "id": teachers[idx].ID})
			}
			return out.EmitSuccess(cmd.CommandPath(), map[string]any{"matches": rows}, nil, nil)
		}
		out.PrintTable(t)
		if len(matches) > 1 && !listOnly {
			return out.Usage("匹配到 %d 位教师，请用更精确的姓名重试", len(matches))
		}
		return nil
	}
	teacher := teachers[matches[0]]
	term, _ := cmd.Flags().GetString("term")
	if term == "" {
		term = app.Config.Term
	}
	courses, err := client.TeacherSchedule(ctx, teacher.ID, term)
	if err != nil {
		return mapJwcError(err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"teacher": teacher, "term": term, "courses": courses}, nil, nil)
	}
	if teacher.Department != "" {
		fmt.Fprintf(out.Stdout, "%s（%s）的课表  %s  共 %d 条\n\n", teacher.Name, teacher.Department, term, len(courses))
	} else {
		fmt.Fprintf(out.Stdout, "%s 的课表  %s  共 %d 条\n\n", teacher.Name, term, len(courses))
	}
	t := &out.Table{Headers: []string{"星期", "节次", "课程", "班级/分组", "地点", "周次"}}
	for _, c := range courses {
		section := fmt.Sprintf("%d-%d", c.StartSection, c.StartSection+c.SectionCount-1)
		if c.SectionCount <= 1 {
			section = fmt.Sprintf("%d", c.StartSection)
		}
		day := "?"
		if c.DayIndex >= 0 && c.DayIndex < 7 {
			day = week.WeekdayNames[c.DayIndex]
		}
		weeks := week.FormatWeeks(c.Weeks)
		if weeks == "" {
			weeks = "每周"
		}
		t.Rows = append(t.Rows, []string{day, section, c.CourseName, c.GroupName, c.Location, weeks})
	}
	out.PrintTable(t)
	return nil
}

func newClassroomCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "classroom",
		Short: "空闲教室查询",
		RunE:  runFreeClassroom,
	}
	cmd.Flags().String("campus", "01", "校区：01 钟山（南京）/ 4y 江阴")
	cmd.Flags().String("term", "", "学期")
	cmd.Flags().Int("week", 0, "第几周（默认当前周）")
	cmd.Flags().Int("weekday", 0, "星期几 1-7（默认今天）")
	cmd.Flags().String("start-date", "", "第 1 周周一")

	schedule := &cobra.Command{
		Use:   "schedule <楼栋名或ID>",
		Short: "查看整栋楼的教室课表",
		Args:  cobra.ExactArgs(1),
		RunE:  runClassroomSchedule,
	}
	schedule.Flags().String("campus", "01", "校区：01 钟山 / 4y 江阴")
	schedule.Flags().String("term", "", "学期")
	schedule.Flags().Int("week", 0, "第几周（默认当前周）")

	buildings := &cobra.Command{
		Use:   "buildings",
		Short: "列出可查询的楼栋",
		RunE:  runClassroomBuildings,
	}
	buildings.Flags().String("campus", "01", "校区：01 钟山 / 4y 江阴")

	cmd.AddCommand(schedule, buildings)
	return cmd
}

func runClassroomBuildings(cmd *cobra.Command, args []string) error {
	sess, err := mustSession()
	if err != nil {
		return err
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	campusCode, _ := cmd.Flags().GetString("campus")
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	buildings, err := jwc.New(jar).Buildings(ctx, campusCode)
	if err != nil {
		return mapJwcError(err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"campus": campusCode, "buildings": buildings}, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "校区 %s 共 %d 栋楼：\n\n", campusCode, len(buildings))
	t := &out.Table{Headers: []string{"楼栋ID", "名称"}}
	for _, b := range buildings {
		t.Rows = append(t.Rows, []string{b.ID, b.Name})
	}
	out.PrintTable(t)
	return nil
}

func freeClassroomContext(cmd *cobra.Command) (campus, term string, weekNo, weekday int, err error) {
	campus, _ = cmd.Flags().GetString("campus")
	term, _ = cmd.Flags().GetString("term")
	startRaw, _ := cmd.Flags().GetString("start-date")
	weekNo, _ = cmd.Flags().GetInt("week")
	weekday, _ = cmd.Flags().GetInt("weekday")
	now := time.Now().In(week.Shanghai)
	if weekNo == 0 || weekday == 0 {
		start, err := resolveStartDate(&model.Schedule{Term: app.Config.Term, SemesterStart: app.Config.SemesterStart}, startRaw)
		if err != nil {
			return "", "", 0, 0, err
		}
		if weekNo == 0 {
			weekNo = week.WeekForDate(start, now)
		}
		if weekday == 0 {
			weekday = int(now.Weekday())
			if weekday == 0 {
				weekday = 7
			}
		}
	}
	if term == "" {
		term = app.Config.Term
	}
	if weekNo < 1 {
		return "", "", 0, 0, out.DataErr("当前日期不在学期内，请用 --week 指定周次")
	}
	return campus, term, weekNo, weekday, nil
}

func runFreeClassroom(cmd *cobra.Command, args []string) error {
	if app.Config.Graduate {
		return out.New(out.ExitNoInput, "GRADUATE_QUERY_UNSUPPORTED", "研究生账号暂不支持空闲教室查询").WithHints("研究生门户没有空闲教室入口")
	}
	sess, err := mustSession()
	if err != nil {
		return err
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	campus, term, weekNo, weekday, err := freeClassroomContext(cmd)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	client := jwc.New(jar)
	rooms, err := client.FreeClassrooms(ctx, campus, term, weekNo, weekday)
	if err != nil {
		return mapJwcError(err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{
			"campus": campus, "term": term, "week": weekNo, "weekday": weekday, "rooms": rooms,
		}, nil, nil)
	}
	dayName := week.WeekdayNames[(weekday+6)%7]
	fmt.Fprintf(out.Stdout, "第 %d 周 %s 空闲教室（共 %d 间）\n\n", weekNo, dayName, len(rooms))
	t := &out.Table{Headers: []string{"教室", "容量", "已借", "空闲节次"}}
	for _, room := range rooms {
		t.Rows = append(t.Rows, []string{
			room.Room, fmt.Sprintf("%d", room.Capacity), fmt.Sprintf("%d", room.Borrowed),
			strings.Join(room.FreeSections, "、"),
		})
	}
	out.PrintTable(t)
	return nil
}

func runClassroomSchedule(cmd *cobra.Command, args []string) error {
	if app.Config.Graduate {
		return out.New(out.ExitNoInput, "GRADUATE_QUERY_UNSUPPORTED", "研究生账号暂不支持教室课表查询").WithHints("研究生门户没有教室课表入口")
	}
	sess, err := mustSession()
	if err != nil {
		return err
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	campus, _ := cmd.Flags().GetString("campus")
	term, _ := cmd.Flags().GetString("term")
	weekNo, _ := cmd.Flags().GetInt("week")
	if weekNo == 0 {
		start, err := resolveStartDate(&model.Schedule{Term: app.Config.Term, SemesterStart: app.Config.SemesterStart}, "")
		if err != nil {
			return err
		}
		weekNo = week.WeekForDate(start, time.Now().In(week.Shanghai))
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	client := jwc.New(jar)
	buildings, err := client.Buildings(ctx, campus)
	if err != nil {
		return mapJwcError(err)
	}
	keyword := strings.TrimSpace(args[0])
	buildingID := ""
	for _, b := range buildings {
		if b.ID == keyword || strings.Contains(b.Name, keyword) {
			buildingID = b.ID
			break
		}
	}
	if buildingID == "" {
		hint := make([]string, 0, 6)
		for i, b := range buildings {
			if i >= 6 {
				break
			}
			hint = append(hint, b.Name+"("+b.ID+")")
		}
		return out.New(out.ExitNoInput, "BUILDING_NOT_FOUND", "没有找到楼栋「%s」", keyword).
			WithHints("可选楼栋："+strings.Join(hint, "、"),
				"或运行 njust-cli classroom buildings --campus "+campus+" 查看全部")
	}
	courses, err := client.ClassroomSchedule(ctx, buildingID, term, weekNo)
	if err != nil {
		return mapJwcError(err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"building": keyword, "week": weekNo, "courses": courses}, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "%s 第 %d 周教室课表（共 %d 条）\n\n", keyword, weekNo, len(courses))
	t := &out.Table{Headers: []string{"教室", "星期", "节次", "课程", "教师", "班级", "周次"}}
	for _, c := range courses {
		t.Rows = append(t.Rows, []string{
			c.Room, week.WeekdayNames[c.DayIndex], fmt.Sprintf("%d-%d", c.StartSection, c.StartSection+c.SectionCount-1),
			c.CourseName, c.Teacher, c.ClassName, week.FormatWeeks(c.Weeks),
		})
	}
	out.PrintTable(t)
	return nil
}
