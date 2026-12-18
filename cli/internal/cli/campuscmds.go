package cli

import (
	"context"
	"fmt"
	"strconv"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/campus"
	"njust-cli/internal/out"
)

func newLibraryCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "library",
		Short: "图书馆检索与馆藏",
	}
	search := &cobra.Command{
		Use:   "search <关键词>",
		Short: "检索图书（免登录）",
		Args:  cobra.ExactArgs(1),
		RunE:  runLibrarySearch,
	}
	search.Flags().String("field", "", "检索字段：any/title/author/keyword/isbn/callno/publisher")
	search.Flags().Int("page", 1, "页码")
	holdings := &cobra.Command{
		Use:   "holdings <marcRecNo>",
		Short: "查看馆藏",
		Args:  cobra.ExactArgs(1),
		RunE:  runLibraryHoldings,
	}
	cmd.AddCommand(search, holdings)
	return cmd
}

func runLibrarySearch(cmd *cobra.Command, args []string) error {
	field, _ := cmd.Flags().GetString("field")
	page, _ := cmd.Flags().GetInt("page")
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	service := campus.NewLibraryService()
	books, total, err := service.Search(ctx, args[0], field, page)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "LIBRARY_FAILED", err, "图书馆检索失败：%v", err).
			WithHints("校外访问可能需要 WebVPN 或校园网")
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"total": total, "books": books, "page": page}, nil, nil)
	}
	if len(books) == 0 {
		fmt.Fprintln(out.Stdout, "没有找到相关图书。")
		return nil
	}
	fmt.Fprintf(out.Stdout, "共 %d 条，第 %d 页：\n\n", total, page)
	t := &out.Table{Headers: []string{"题名", "责任者", "出版社", "年份", "索书号", "可借", "marcNo"}}
	for _, b := range books {
		t.Rows = append(t.Rows, []string{
			b.Title, b.Author, b.Publisher, b.PubYear, b.CallNo,
			strconv.Itoa(b.Copies), b.MarcRecNo,
		})
	}
	out.PrintTable(t)
	return nil
}

func runLibraryHoldings(cmd *cobra.Command, args []string) error {
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	service := campus.NewLibraryService()
	holdings, err := service.Holdings(ctx, args[0])
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "LIBRARY_FAILED", err, "查询馆藏失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"marcRecNo": args[0], "holdings": holdings}, nil, nil)
	}
	if len(holdings) == 0 {
		fmt.Fprintln(out.Stdout, "没有馆藏信息。")
		return nil
	}
	t := &out.Table{Headers: []string{"校区", "馆藏地", "索书号", "条码", "状态"}}
	for _, h := range holdings {
		status := h.Status
		if h.Available {
			status = "可借"
		}
		t.Rows = append(t.Rows, []string{h.Campus, h.Room, h.CallNo, h.Barcode, status})
	}
	out.PrintTable(t)
	return nil
}

func newEnergyCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "energy",
		Short: "宿舍电费（江阴 yff）",
	}
	yff := &cobra.Command{
		Use:   "yff <房号>",
		Short: "查询江阴校区宿舍电费与用能",
		Args:  cobra.ExactArgs(1),
		RunE:  runYFFEnergy,
	}
	yff.Flags().String("month", "", "查询月份（YYYY-MM，默认本月）")
	yff.Flags().String("kind", "day", "用电曲线粒度：day|month")
	cmd.AddCommand(yff, newEcardEnergyCmd())
	return cmd
}

func runYFFEnergy(cmd *cobra.Command, args []string) error {
	month, _ := cmd.Flags().GetString("month")
	kindRaw, _ := cmd.Flags().GetString("kind")
	kind := 1
	if kindRaw == "month" {
		kind = 2
	}
	if month == "" {
		month = time.Now().In(time.FixedZone("CST", 8*3600)).Format("2006-01")
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	service := campus.NewYFFService()
	token, err := service.Login(ctx, args[0])
	if err != nil {
		if err == campus.ErrRoomNotFound {
			return out.DataErr("没有查到宿舍 %s，请确认楼栋+房号（如 10103）", args[0])
		}
		return out.Wrap(out.ExitUnavailable, "YFF_FAILED", err, "电费登录失败：%v", err)
	}
	home, err := service.Home(ctx, token)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "YFF_FAILED", err, "查询电费失败：%v", err)
	}
	points, total, err := service.Energy(ctx, token, home.OwnerDtsID, month, kind)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "YFF_FAILED", err, "查询用能失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{
			"roomNo": home.RoomNo, "balance": home.Balance, "yesterdayUse": home.YesterdayUse,
			"statusName": home.StatusName, "month": month, "total": total, "points": points,
		}, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "%s  %s\n", out.Bold("宿舍 "+home.RoomNo), home.StatusName)
	fmt.Fprintf(out.Stdout, "余额：%.2f 度   昨日用电：%.2f 度\n", home.Balance, home.YesterdayUse)
	if len(points) > 0 {
		fmt.Fprintf(out.Stdout, "\n%s 用电（合计约 %d 度）：\n", month, total)
		limit := len(points)
		if limit > 15 {
			limit = 15
		}
		t := &out.Table{Headers: []string{"时间", "用电量"}}
		for _, p := range points[:limit] {
			t.Rows = append(t.Rows, []string{p.Time, fmt.Sprintf("%.2f", p.PowerUse)})
		}
		out.PrintTable(t)
		if len(points) > limit {
			fmt.Fprintf(out.Stdout, "（仅显示前 %d 条，共 %d 条）\n", limit, len(points))
		}
	}
	return nil
}
