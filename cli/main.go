// njust-cli 是面向南理工学生的命令行课表工具（Go 重写，不依赖 Flutter/Dart）。
package main

import (
	"os"

	"njust-cli/internal/cli"
)

// version 由构建时注入：go build -ldflags "-X main.version=1.0.0"
var version = "0.1.0-dev"

func main() {
	cli.Version = version
	os.Exit(cli.Execute())
}
