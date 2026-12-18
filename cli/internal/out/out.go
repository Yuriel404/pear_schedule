// Package out 定义 CLI 的输出契约：JSON 信封、人类可读表格、退出码与错误。
package out

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strings"

	"github.com/mattn/go-runewidth"
)

// 标准输出/错误输出；测试可替换。
var (
	Stdout io.Writer = os.Stdout
	Stderr io.Writer = os.Stderr
	// JSONMode 为 true 时成功/失败都输出 JSON 信封。
	JSONMode bool
	// NoColor 关闭 ANSI 颜色。
	NoColor bool
	// Quiet 抑制非结果性输出。
	Quiet bool
)

// 退出码（对齐 sysexits，沿用仓库既有 64/65/66/70 先例）。
const (
	ExitOK          = 0
	ExitMismatch    = 1  // 预期的“不一致”结果（--check/--verify）
	ExitPartial     = 10 // 部分成功（批量）
	ExitUsage       = 64 // 用法错误
	ExitData        = 65 // 数据/解析/校验错误
	ExitNoInput     = 66 // 输入文件缺失或不可读
	ExitUnavailable = 69 // 上游不可用
	ExitSoftware    = 70 // 内部错误
	ExitIO          = 74 // 本地 IO 失败
	ExitTemp        = 75 // 可重试的临时失败/限流
	ExitPerm        = 77 // 权限/凭据缺失或过期
	ExitConfig      = 78 // 配置/依赖缺失
)

// ErrorBody 是信封里的错误体。
type ErrorBody struct {
	Code      string   `json:"code"`
	Message   string   `json:"message"`
	Retryable bool     `json:"retryable,omitempty"`
	Hints     []string `json:"hints,omitempty"`
}

// Envelope 是统一的 JSON 输出结构。
type Envelope struct {
	Schema   string         `json:"schema"`
	OK       bool           `json:"ok"`
	Command  string         `json:"command"`
	Data     any            `json:"data,omitempty"`
	Warnings []string       `json:"warnings,omitempty"`
	Meta     map[string]any `json:"meta,omitempty"`
	Error    *ErrorBody     `json:"error,omitempty"`
}

// ExitError 是带退出码与稳定错误码的错误。
type ExitError struct {
	Code    int
	ErrCode string
	Message string
	Hints   []string
	Retry   bool
	Cause   error
}

func (e *ExitError) Error() string {
	if e.Cause != nil && e.Message == "" {
		return e.Cause.Error()
	}
	return e.Message
}

func (e *ExitError) Unwrap() error { return e.Cause }

// New 构造 ExitError。
func New(code int, errCode, format string, args ...any) *ExitError {
	return &ExitError{Code: code, ErrCode: errCode, Message: fmt.Sprintf(format, args...)}
}

// Wrap 构造带底层错误的 ExitError。
func Wrap(code int, errCode string, err error, format string, args ...any) *ExitError {
	return &ExitError{Code: code, ErrCode: errCode, Message: fmt.Sprintf(format, args...), Cause: err}
}

// WithHints 追加修复建议。
func (e *ExitError) WithHints(hints ...string) *ExitError {
	e.Hints = append(e.Hints, hints...)
	return e
}

// Retryable 标记可重试。
func (e *ExitError) Retryable() *ExitError {
	e.Retry = true
	return e
}

// 常用错误构造器。
func Usage(format string, args ...any) *ExitError {
	return New(ExitUsage, "USAGE", format, args...)
}

func DataErr(format string, args ...any) *ExitError {
	return New(ExitData, "PARSE_FORMAT", format, args...)
}

func NoInput(format string, args ...any) *ExitError {
	return New(ExitNoInput, "INPUT_NOT_FOUND", format, args...)
}

func AuthRequired(format string, args ...any) *ExitError {
	return New(ExitPerm, "AUTH_REQUIRED", format, args...)
}

func AuthExpired(format string, args ...any) *ExitError {
	return New(ExitPerm, "SESSION_EXPIRED", format, args...)
}

func CaptchaRequired(format string, args ...any) *ExitError {
	return New(ExitPerm, "CAPTCHA_REQUIRED", format, args...)
}

func Network(format string, args ...any) *ExitError {
	return New(ExitUnavailable, "NETWORK_UNREACHABLE", format, args...)
}

func TempFail(format string, args ...any) *ExitError {
	return New(ExitTemp, "UPSTREAM_REFUSED", format, args...).Retryable()
}

func ConfigErr(format string, args ...any) *ExitError {
	return New(ExitConfig, "CONFIG_ERROR", format, args...)
}

// EmitSuccess 输出成功结果。JSON 模式输出信封；否则由调用方决定人类可读输出。
func EmitSuccess(command string, data any, warnings []string, meta map[string]any) error {
	if !JSONMode {
		return nil
	}
	env := Envelope{Schema: "njust.cli/v1", OK: true, Command: command, Data: data, Warnings: warnings, Meta: meta}
	enc := json.NewEncoder(Stdout)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	return enc.Encode(env)
}

// EmitError 输出失败结果并返回退出码。
func EmitError(command string, err error) int {
	exitErr := AsExitError(err)
	if JSONMode {
		env := Envelope{Schema: "njust.cli/v1", OK: false, Command: command, Error: &ErrorBody{
			Code: exitErr.ErrCode, Message: exitErr.Message, Retryable: exitErr.Retry, Hints: exitErr.Hints,
		}}
		enc := json.NewEncoder(Stderr)
		enc.SetEscapeHTML(false)
		enc.SetIndent("", "  ")
		_ = enc.Encode(env)
	} else {
		fmt.Fprintf(Stderr, "%s %s\n", Red("错误："), exitErr.Message)
		if exitErr.ErrCode != "" {
			fmt.Fprintf(Stderr, "  代码：%s（退出码 %d）\n", exitErr.ErrCode, exitErr.Code)
		}
		for _, hint := range exitErr.Hints {
			fmt.Fprintf(Stderr, "  提示：%s\n", hint)
		}
	}
	return exitErr.Code
}

// AsExitError 把任意错误转成 ExitError。
func AsExitError(err error) *ExitError {
	if err == nil {
		return &ExitError{Code: ExitOK}
	}
	if e, ok := err.(*ExitError); ok {
		return e
	}
	return &ExitError{Code: ExitSoftware, ErrCode: "INTERNAL", Message: err.Error(), Cause: err}
}

// Table 是一个简单的终端表格（按显示宽度对齐，支持中文）。
type Table struct {
	Headers []string
	Rows    [][]string
	// Align: -1 左对齐，0 居中，1 右对齐；缺省全部左对齐。
	Align  []int
	Indent string
}

// Render 渲染表格。
func (t *Table) Render() string {
	cols := len(t.Headers)
	for _, row := range t.Rows {
		if len(row) > cols {
			cols = len(row)
		}
	}
	if cols == 0 {
		return ""
	}
	// 预先把过长的单元格截断，避免课表/大纲里的长文本把表格撑到屏幕外。
	rows := make([][]string, len(t.Rows))
	for r, row := range t.Rows {
		cells := make([]string, len(row))
		for i, cell := range row {
			cells[i] = truncateCell(cell, maxCellWidth)
		}
		rows[r] = cells
	}
	widths := make([]int, cols)
	for i, h := range t.Headers {
		widths[i] = runewidth.StringWidth(h)
	}
	for _, row := range rows {
		for i := 0; i < cols && i < len(row); i++ {
			if w := runewidth.StringWidth(row[i]); w > widths[i] {
				widths[i] = w
			}
		}
	}
	var b strings.Builder
	if len(t.Headers) > 0 {
		b.WriteString(t.Indent)
		for i, h := range t.Headers {
			if i > 0 {
				b.WriteString("  ")
			}
			b.WriteString(pad(h, widths[i], t.alignOf(i)))
		}
		b.WriteString("\n")
		b.WriteString(t.Indent)
		total := 0
		for i := range widths {
			total += widths[i]
		}
		b.WriteString(strings.Repeat("─", total+2*(cols-1)))
		b.WriteString("\n")
	}
	for _, row := range rows {
		b.WriteString(t.Indent)
		for i := 0; i < cols; i++ {
			cell := ""
			if i < len(row) {
				cell = row[i]
			}
			if i > 0 {
				b.WriteString("  ")
			}
			b.WriteString(pad(cell, widths[i], t.alignOf(i)))
		}
		b.WriteString("\n")
	}
	return b.String()
}

const maxCellWidth = 72

// truncateCell 按显示宽度截断单元格，超出部分用省略号代替。
func truncateCell(s string, maxWidth int) string {
	if maxWidth <= 0 || runewidth.StringWidth(s) <= maxWidth {
		return s
	}
	var b strings.Builder
	width := 0
	for _, r := range s {
		w := runewidth.RuneWidth(r)
		if width+w > maxWidth-1 {
			break
		}
		b.WriteRune(r)
		width += w
	}
	b.WriteString("…")
	return b.String()
}

func (t *Table) alignOf(i int) int {
	if i < len(t.Align) {
		return t.Align[i]
	}
	return -1
}

func pad(s string, width, align int) string {
	gap := width - runewidth.StringWidth(s)
	if gap <= 0 {
		return s
	}
	switch align {
	case 1:
		return strings.Repeat(" ", gap) + s
	case 0:
		left := gap / 2
		return strings.Repeat(" ", left) + s + strings.Repeat(" ", gap-left)
	default:
		return s + strings.Repeat(" ", gap)
	}
}

// PrintTable 输出表格。
func PrintTable(t *Table) {
	fmt.Fprint(Stdout, t.Render())
}

func colorize(code, s string) string {
	if NoColor || !isTTY() {
		return s
	}
	return "\x1b[" + code + "m" + s + "\x1b[0m"
}

func isTTY() bool {
	f, ok := Stdout.(*os.File)
	if !ok {
		return false
	}
	info, err := f.Stat()
	if err != nil {
		return false
	}
	return info.Mode()&os.ModeCharDevice != 0
}

// 颜色辅助。
func Cyan(s string) string   { return colorize("36", s) }
func Green(s string) string  { return colorize("32", s) }
func Yellow(s string) string { return colorize("33", s) }
func Red(s string) string    { return colorize("31", s) }
func Bold(s string) string   { return colorize("1", s) }
func Dim(s string) string    { return colorize("2", s) }
