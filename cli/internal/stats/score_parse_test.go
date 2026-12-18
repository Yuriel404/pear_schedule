package stats

// parseScoreNumberForTest 暴露给测试的分数字解析（生产实现位于 parse 包）。
// 这里复制一份最小实现，避免 stats 包反向依赖 parse。
func parseScoreNumberForTest(raw string) (float64, bool) {
	textMap := map[string]float64{
		"优": 90, "优-": 87, "良+": 83, "良": 80, "良-": 76,
		"中+": 73, "中": 70, "中-": 66, "及格": 60,
	}
	if v, ok := textMap[raw]; ok {
		return v, true
	}
	normalized := ""
	for _, r := range raw {
		if r == '，' {
			r = ','
		}
		if r == ',' {
			r = '.'
		}
		if r == ' ' || r == '\t' {
			continue
		}
		normalized += string(r)
	}
	var value float64
	var seenDot bool
	var frac float64 = 1
	for _, r := range normalized {
		switch {
		case r >= '0' && r <= '9':
			if seenDot {
				frac /= 10
				value += float64(r-'0') * frac
			} else {
				value = value*10 + float64(r-'0')
			}
		case r == '.':
			seenDot = true
		default:
			return 0, false
		}
	}
	return value, true
}
