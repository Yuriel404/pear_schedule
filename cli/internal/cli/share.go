package cli

import (
	"fmt"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/snapshot"
	"njust-cli/internal/week"
)

func newShareCmd() *cobra.Command {
	cmd := &cobra.Command{Use: "share", Short: "课表分享（离线快照码 / 共同空闲）"}

	snap := &cobra.Command{Use: "snapshot", Short: "离线快照码（NJSC1:...）"}
	encode := &cobra.Command{
		Use:   "encode",
		Short: "把课表编码成可粘贴的分享码",
		RunE:  runSnapshotEncode,
	}
	encode.Flags().String("input", "", "课表 JSON / xls / html（默认用本地缓存）")
	encode.Flags().String("term", "", "学期")
	encode.Flags().String("owner", "", "分享者昵称（可选）")

	decode := &cobra.Command{
		Use:   "decode <快照码>",
		Short: "解析分享码并显示课表",
		Args:  cobra.ExactArgs(1),
		RunE:  runSnapshotDecode,
	}
	decode.Flags().Bool("save", false, "把解析出的课表保存为本地缓存（覆盖同 term）")

	free := &cobra.Command{
		Use:   "free <快照码> [快照码...]",
		Short: "计算多人的共同空闲时段",
		Args:  cobra.MinimumNArgs(1),
		RunE:  runSnapshotFree,
	}
	free.Flags().Int("week", 0, "第几周（默认当前周）")
	free.Flags().String("start-date", "", "第 1 周周一")
	free.Flags().Int("sections", 13, "参与计算的节次数（默认 13，不含网课）")

	snap.AddCommand(encode, decode, free)
	cmd.AddCommand(snap)
	return cmd
}

func runSnapshotEncode(cmd *cobra.Command, args []string) error {
	input, _ := cmd.Flags().GetString("input")
	term, _ := cmd.Flags().GetString("term")
	owner, _ := cmd.Flags().GetString("owner")
	s, err := app.loadScheduleFromInput(input, term)
	if err != nil {
		return err
	}
	sn, err := snapshot.FromSchedule(s, owner, time.Now())
	if err != nil {
		return out.Wrap(out.ExitData, "SNAPSHOT_FAILED", err, "%v", err)
	}
	code, err := sn.Encode()
	if err != nil {
		return out.Wrap(out.ExitData, "SNAPSHOT_FAILED", err, "编码失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{
			"code": code, "owner": sn.Owner, "courses": len(sn.Courses), "prefix": snapshot.Prefix,
		}, nil, nil)
	}
	fmt.Fprintln(out.Stdout, code)
	fmt.Fprintln(out.Stderr, out.Dim(fmt.Sprintf("（含 %d 门课；只含课程名/星期/节次/周次，不含教师、地点与个人信息）", len(sn.Courses))))
	return nil
}

func runSnapshotDecode(cmd *cobra.Command, args []string) error {
	sn, err := snapshot.Decode(args[0])
	if err != nil {
		return out.Wrap(out.ExitData, "SNAPSHOT_INVALID", err, "%v", err)
	}
	s := sn.ToSchedule()
	save, _ := cmd.Flags().GetBool("save")
	if save {
		if err := app.Paths.SaveSchedule(s); err != nil {
			return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存课表失败：%v", err)
		}
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"snapshot": sn, "schedule": s}, nil, nil)
	}
	owner := sn.Owner
	if strings.TrimSpace(owner) == "" {
		owner = "同学"
	}
	fmt.Fprintf(out.Stdout, "分享者：%s  共 %d 门课\n\n", owner, len(sn.Courses))
	out.PrintTable(&out.Table{Headers: []string{"星期", "节次", "课程", "周次"}, Rows: snapshotRows(sn)})
	if save {
		fmt.Fprintln(out.Stdout, "\n已保存为本地课表缓存。")
	}
	return nil
}

func snapshotRows(sn *snapshot.Snapshot) [][]string {
	var rows [][]string
	for _, c := range sn.Courses {
		section := fmt.Sprintf("%d-%d", c.StartSection+1, c.StartSection+c.SectionCount)
		if c.SectionCount <= 1 {
			section = fmt.Sprintf("%d", c.StartSection+1)
		}
		weeks := week.FormatWeeks(c.Weeks)
		if weeks == "" {
			weeks = "每周"
		}
		rows = append(rows, []string{week.WeekdayNames[c.DayIndex%7], section, c.Title, weeks})
	}
	return rows
}

func runSnapshotFree(cmd *cobra.Command, args []string) error {
	weekNo, _ := cmd.Flags().GetInt("week")
	startRaw, _ := cmd.Flags().GetString("start-date")
	sections, _ := cmd.Flags().GetInt("sections")
	snaps := make([]*snapshot.Snapshot, 0, len(args))
	for _, code := range args {
		sn, err := snapshot.Decode(code)
		if err != nil {
			return out.Wrap(out.ExitData, "SNAPSHOT_INVALID", err, "第 %d 个分享码无效：%v", len(snaps)+1, err)
		}
		snaps = append(snaps, sn)
	}
	if weekNo == 0 {
		start, err := resolveStartDate(&model.Schedule{Term: app.Config.Term, SemesterStart: app.Config.SemesterStart}, startRaw)
		if err != nil {
			return err
		}
		weekNo = week.WeekForDate(start, time.Now().In(week.Shanghai))
	}
	slots := snapshot.CommonFreeSlots(snaps, weekNo, sections)
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"week": weekNo, "slots": slots}, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "第 %d 周 %d 人的共同空闲：\n\n", weekNo, len(snaps))
	if len(slots) == 0 {
		fmt.Fprintln(out.Stdout, "没有共同空闲时段。")
		return nil
	}
	t := &out.Table{Headers: []string{"星期", "节次", "时长"}}
	for _, slot := range slots {
		section := fmt.Sprintf("%d-%d", slot.StartSection, slot.StartSection+slot.SectionCount-1)
		if slot.SectionCount <= 1 {
			section = fmt.Sprintf("%d", slot.StartSection)
		}
		t.Rows = append(t.Rows, []string{week.WeekdayNames[slot.DayIndex], section, fmt.Sprintf("%d 节", slot.SectionCount)})
	}
	out.PrintTable(t)
	return nil
}
