package cli

import (
	"bytes"
	"os"
	"testing"

	"njust-cli/internal/out"
)

// run 执行一次命令并捕获输出。
func run(t *testing.T, args ...string) (int, string, string) {
	t.Helper()
	var stdout, stderr bytes.Buffer
	oldOut, oldErr := out.Stdout, out.Stderr
	oldJSON, oldColor, oldQuiet := out.JSONMode, out.NoColor, out.Quiet
	out.Stdout, out.Stderr = &stdout, &stderr
	out.JSONMode, out.NoColor, out.Quiet = false, true, false
	defer func() {
		out.Stdout, out.Stderr = oldOut, oldErr
		out.JSONMode, out.NoColor, out.Quiet = oldJSON, oldColor, oldQuiet
	}()
	code := ExecuteArgs(args)
	return code, stdout.String(), stderr.String()
}

func TestOfflineFlow(t *testing.T) {
	t.Setenv("NJUST_CLI_HOME", t.TempDir())
	fixture := "../../testdata/schedule_2026-2027-1_all.xls"

	code, stdout, stderr := run(t, "schedule", "import", fixture)
	if code != 0 {
		t.Fatalf("import exit = %d, stderr = %s", code, stderr)
	}
	if !bytes.Contains([]byte(stdout), []byte("已导入课表")) {
		t.Fatalf("import stdout = %s", stdout)
	}

	code, stdout, stderr = run(t, "schedule", "--week", "11", "--start-date", "2026-08-24")
	if code != 0 {
		t.Fatalf("week exit = %d, stderr = %s", code, stderr)
	}
	if !bytes.Contains([]byte(stdout), []byte("第 11 周课表")) {
		t.Fatalf("week stdout = %s", stdout)
	}

	code, _, stderr = run(t, "schedule", "ics", "--start-date", "2026-08-24", "--out", t.TempDir()+"/kb.ics", "--json")
	if code != 0 {
		t.Fatalf("ics exit = %d, stderr = %s", code, stderr)
	}

	code, stdout, stderr = run(t, "share", "snapshot", "encode", "--owner", "测试", "--json")
	if code != 0 {
		t.Fatalf("snapshot encode exit = %d, stderr = %s", code, stderr)
	}
	if !bytes.Contains([]byte(stdout), []byte(`"code": "NJSC1:`)) {
		t.Fatalf("snapshot stdout = %s", stdout)
	}
}

func TestCheckExitCode(t *testing.T) {
	t.Setenv("NJUST_CLI_HOME", t.TempDir())
	// 未导入课表时查看周课表应返回 66。
	code, _, stderr := run(t, "schedule", "--week", "1", "--start-date", "2026-08-24")
	if code != out.ExitNoInput {
		t.Fatalf("exit = %d, want %d, stderr = %s", code, out.ExitNoInput, stderr)
	}
	if !bytes.Contains([]byte(stderr), []byte("NO_SCHEDULE")) {
		t.Fatalf("stderr = %s", stderr)
	}
}

func TestTUIDump(t *testing.T) {
	t.Setenv("NJUST_CLI_HOME", t.TempDir())
	if code, _, stderr := run(t, "schedule", "import", "../../testdata/schedule_2026-2027-1_all.xls"); code != 0 {
		t.Fatalf("import exit = %d, stderr = %s", code, stderr)
	}
	code, stdout, stderr := run(t, "tui", "--dump", "--page", "week", "--week", "11", "--start-date", "2026-08-24", "--width", "110", "--height", "28")
	if code != 0 {
		t.Fatalf("tui dump exit = %d, stderr = %s", code, stderr)
	}
	for _, want := range []string{"njust-cli", "第 11 周课表", "航天火工品", "2026-11-02"} {
		if !bytes.Contains([]byte(stdout), []byte(want)) {
			t.Fatalf("tui dump missing %q:\n%s", want, stdout)
		}
	}
	if bytes.Contains([]byte(stdout), []byte("\x1b[")) {
		t.Fatal("tui --dump 不应输出 ANSI 转义序列")
	}
}

func TestMain(m *testing.M) {
	os.Exit(m.Run())
}
