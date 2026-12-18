package report

import (
	"strconv"
)

// roundHalfAwayDiv 返回 num/den 四舍五入到整数，.5 远离零。
//
// Dart 的 double.round() / num.toStringAsFixed() 在恰好半值时都是「远离零」
// （0.5 → 1、-0.5 → -1）；Go 的 strconv/fmt 走的是「银行家舍入」，直接用会
// 在个别数字上和 App 差一分，所以这里统一用有理数自己算，避免浮点误差。
//
// den 必须为正数；num 可正可负。
func roundHalfAwayDiv(num, den int64) int64 {
	if den <= 0 {
		return 0
	}
	negative := num < 0
	if negative {
		num = -num
	}
	quotient := num / den
	if remainder := num % den; remainder*2 >= den {
		quotient++
	}
	if negative {
		return -quotient
	}
	return quotient
}

// formatFixed 把有理数 num/den 按 decimals 位小数格式化（半值远离零）。
//
// 等价于 Dart 的 `(num / den).toStringAsFixed(decimals)`，但全程用整数运算：
// 报告里的换算（总学时 / 工作日 / 电影 / 步行 / 占用率）都是整数比，用浮点
// 反而可能在 .5 附近出现 4.7499999 之类的偏差。
func formatFixed(num, den int64, decimals int) string {
	if den <= 0 {
		return "0"
	}
	if decimals < 0 {
		decimals = 0
	}
	if decimals > 18 {
		decimals = 18
	}
	scale := int64(1)
	for i := 0; i < decimals; i++ {
		scale *= 10
	}
	rounded := roundHalfAwayDiv(num*scale, den)
	negative := rounded < 0
	if negative {
		rounded = -rounded
	}
	digits := strconv.FormatInt(rounded, 10)
	if decimals == 0 {
		if negative {
			return "-" + digits
		}
		return digits
	}
	for len(digits) <= decimals {
		digits = "0" + digits
	}
	out := digits[:len(digits)-decimals] + "." + digits[len(digits)-decimals:]
	if negative {
		return "-" + out
	}
	return out
}
