package cli

import (
	"context"
	"fmt"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/history"
	"njust-cli/internal/out"
)

func newHistoryCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "history",
		Short: "校史上的今天（history.njust.store）",
	}
	today := &cobra.Command{
		Use:   "today",
		Short: "查看今天的校史条目",
		RunE:  runHistoryToday,
	}
	cmd.AddCommand(today)
	cmd.RunE = runHistoryToday
	return cmd
}

func runHistoryToday(cmd *cobra.Command, args []string) error {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	events, err := history.FetchToday(ctx)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "HISTORY_FAILED", err, "获取校史失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), events, nil, nil)
	}
	if len(events) == 0 {
		fmt.Fprintln(out.Stdout, "今天没有收录的校史条目。")
		return nil
	}
	date := events[0].Date
	fmt.Fprintf(out.Stdout, "校史上的今天 · %s（%d 条）\n", date, len(events))
	for _, event := range events {
		fmt.Fprintf(out.Stdout, "\n%d年  %s\n", event.Year, out.Bold(event.Title))
		if event.Content != "" {
			fmt.Fprintln(out.Stdout, "  "+event.Summary(0))
		}
		if event.SourceURL != "" {
			fmt.Fprintln(out.Stdout, "  "+out.Dim(event.SourceURL))
		}
	}
	return nil
}
