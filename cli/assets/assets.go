// Package assets 内嵌 njust-cli 运行期需要的本地数据文件。
//
// 只放随二进制分发的静态资源：go:embed 在编译期把字节写进可执行文件，
// 运行期不依赖工作目录，离线也能用。
package assets

import _ "embed"

// CourseCategoriesJSON 是课程类别映射库（教务课程号 → 类别）的原始 JSON。
//
// 与 App 的 assets/course_categories.json 同一份数据，由
// tool/build_course_categories.py 生成；学期报告的「课程成分」优先按课程号
// 查这张表，查不到才退回关键词规则（见 internal/report/catalog.go）。
//
//go:embed course_categories.json
var CourseCategoriesJSON []byte
