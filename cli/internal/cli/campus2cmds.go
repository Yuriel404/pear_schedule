package cli

import (
	"context"
	"fmt"
	"sort"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/campus"
	"njust-cli/internal/out"
)

func newLostFoundCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "lostfound",
		Short: "失物招领（只读）",
	}
	list := &cobra.Command{
		Use:   "list",
		Short: "查看失物招领/寻物列表",
		RunE:  runLostFoundList,
	}
	list.Flags().String("kind", "zl", "zl=招领 / xw=寻物")
	list.Flags().String("category", "all", "物品类型（all 或 WP_* 代码）")
	list.Flags().Int("page", 1, "页码")
	list.Flags().Int("page-size", 10, "每页条数")
	list.Flags().String("search", "", "关键字检索（标题/描述）")
	show := &cobra.Command{
		Use:   "show <记录ID>",
		Short: "查看失物招领详情",
		Args:  cobra.ExactArgs(1),
		RunE:  runLostFoundShow,
	}
	show.Flags().String("kind", "zl", "zl=招领 / xw=寻物")
	cmd.AddCommand(list, show)
	return cmd
}

func runLostFoundList(cmd *cobra.Command, args []string) error {
	sess, err := mustSession()
	if err != nil {
		return err
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	kind, _ := cmd.Flags().GetString("kind")
	category, _ := cmd.Flags().GetString("category")
	page, _ := cmd.Flags().GetInt("page")
	pageSize, _ := cmd.Flags().GetInt("page-size")
	search, _ := cmd.Flags().GetString("search")
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	service := campus.NewLostFoundService()
	if err := service.AutoLogin(ctx, jar, app.Config.StudentID); err != nil {
		if err == campus.ErrEhallSessionExpired {
			return out.AuthExpired("ehall 登录状态已失效").WithHints("重新运行 njust-cli login")
		}
		return out.Wrap(out.ExitUnavailable, "EHALL_LOGIN_FAILED", err, "进入 ehall 失败：%v", err)
	}
	kindRaw := kind
	if kindRaw == "招领" {
		kindRaw = "zl"
	}
	if kindRaw == "寻物" {
		kindRaw = "xw"
	}
	items, total, err := service.Search(ctx, kindRaw, category, search, page, pageSize)
	if err != nil {
		if err == campus.ErrEhallSessionExpired {
			return out.AuthExpired("ehall 登录状态已失效").WithHints("重新运行 njust-cli login")
		}
		return out.Wrap(out.ExitUnavailable, "LOSTFOUND_FAILED", err, "查询失物招领失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"kind": kindRaw, "total": total, "items": items, "page": page}, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "共 %d 条\n\n", total)
	t := &out.Table{Headers: []string{"ID", "标题", "物品类型", "发布时间", "地点", "状态"}}
	for _, item := range items {
		t.Rows = append(t.Rows, []string{item.ID, item.Title, item.Category, item.PublishTime, item.Place, item.Status})
	}
	out.PrintTable(t)
	return nil
}

func runLostFoundShow(cmd *cobra.Command, args []string) error {
	sess, err := mustSession()
	if err != nil {
		return err
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	kind, _ := cmd.Flags().GetString("kind")
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	service := campus.NewLostFoundService()
	if err := service.AutoLogin(ctx, jar, app.Config.StudentID); err != nil {
		if err == campus.ErrEhallSessionExpired {
			return out.AuthExpired("ehall 登录状态已失效").WithHints("重新运行 njust-cli login")
		}
		return out.Wrap(out.ExitUnavailable, "EHALL_LOGIN_FAILED", err, "进入 ehall 失败：%v", err)
	}
	item, err := service.Detail(ctx, args[0], kind)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "LOSTFOUND_FAILED", err, "查询失物详情失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), item, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "%s\n", out.Bold(item.Title))
	fmt.Fprintf(out.Stdout, "ID：%s  类型：%s  状态：%s\n", item.ID, item.Category, item.Status)
	fmt.Fprintf(out.Stdout, "发布时间：%s  地点：%s\n", item.PublishTime, item.Place)
	if item.Contact != "" {
		fmt.Fprintf(out.Stdout, "联系方式：%s（%s）\n", item.Contact, item.ContactType)
	}
	if item.Description != "" {
		fmt.Fprintf(out.Stdout, "\n%s\n", item.Description)
	}
	return nil
}

func newExperimentCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "experiment",
		Short: "实验教学任务（只读）",
	}
	list := &cobra.Command{
		Use:   "list",
		Short: "查看本学期实验安排",
		RunE:  runExperimentList,
	}
	cmd.AddCommand(list)
	return cmd
}

func runExperimentList(cmd *cobra.Command, args []string) error {
	sess, err := mustSession()
	if err != nil {
		return err
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	service := campus.NewExperimentService()
	if err := service.AutoLogin(ctx, jar); err != nil {
		if err == campus.ErrExperimentSessionExpired {
			return out.AuthExpired("实验教学系统会话已失效").WithHints("重新运行 njust-cli login")
		}
		return out.Wrap(out.ExitUnavailable, "EXPERIMENT_LOGIN_FAILED", err, "进入实验教学系统失败：%v", err)
	}
	tasks, err := service.List(ctx)
	if err != nil {
		if err == campus.ErrExperimentSessionExpired {
			return out.AuthExpired("实验教学系统会话已失效").WithHints("重新运行 njust-cli login")
		}
		return out.Wrap(out.ExitUnavailable, "EXPERIMENT_FAILED", err, "查询实验任务失败：%v", err)
	}
	sort.SliceStable(tasks, func(i, j int) bool {
		if tasks[i].Date != tasks[j].Date {
			if tasks[i].Date == "" {
				return false
			}
			if tasks[j].Date == "" {
				return true
			}
			return tasks[i].Date < tasks[j].Date
		}
		return tasks[i].StartTime < tasks[j].StartTime
	})
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"tasks": tasks}, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "共 %d 项实验任务\n\n", len(tasks))
	t := &out.Table{Headers: []string{"日期", "时间", "课程", "实验", "地点", "教师", "截止"}}
	for _, task := range tasks {
		when := task.Date
		if task.StartTime != "" {
			when = task.Date + " " + task.StartTime + "-" + task.EndTime
		}
		location := task.Location
		if location == "" {
			location = "未排课"
		}
		teacher := task.Teacher
		if teacher == "" {
			teacher = "-"
		}
		t.Rows = append(t.Rows, []string{when, "", task.CourseName, task.Name, location, teacher, task.Deadline})
	}
	out.PrintTable(t)
	return nil
}

func newEcardEnergyCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "ecard",
		Short: "南京校区一卡通宿舍电费（只读）",
		RunE:  runEcardEnergy,
	}
	cmd.Flags().Int("feeitem", 181, "缴费项目 ID（电费默认 181）")
	return cmd
}

func runEcardEnergy(cmd *cobra.Command, args []string) error {
	sess, err := mustSession()
	if err != nil {
		return err
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	feeitem, _ := cmd.Flags().GetInt("feeitem")
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	service := campus.NewEcardService()
	if err := service.AutoLogin(ctx, jar); err != nil {
		if err == campus.ErrEcardSessionExpired {
			return out.AuthExpired("一卡通会话已失效").WithHints("重新运行 njust-cli login")
		}
		return out.Wrap(out.ExitUnavailable, "ECARD_LOGIN_FAILED", err, "进入一卡通失败：%v", err)
	}
	balance, err := service.Balance(ctx, service.Token(), feeitem)
	if err != nil {
		if err == campus.ErrEcardSessionExpired {
			return out.AuthExpired("一卡通会话已失效").WithHints("重新运行 njust-cli login")
		}
		return out.Wrap(out.ExitUnavailable, "ECARD_FAILED", err, "查询电费失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), balance, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "房间：%s\n剩余电量：%.2f 度\n", balance.Room, balance.Balance)
	if balance.ReadAt != "" {
		fmt.Fprintf(out.Stdout, "抄表时间：%s\n", balance.ReadAt)
	}
	return nil
}
