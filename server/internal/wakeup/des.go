package wakeup

// WakeUp 私有 DES 实现。
//
// 该实现不是标准 DES：按字节最低位优先取位、使用非标准 PC2（保留 46 而非常见的
// 47）、自定义补位规则，并以「半字节位序反转」的方式输出十六进制。因此**不能**
// 换成标准库 crypto/des，替换后 signA 与 signB 全部对不上。
//
// 表项来源：对 WakeUp 6.1.70 的 libbaseutil.so 静态分析结果，
// 交叉验证见 https://github.com/airline233/WakeUpDecoder 。

var ipTable = [64]int{
	57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3,
	61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7,
	56, 48, 40, 32, 24, 16, 8, 0, 58, 50, 42, 34, 26, 18, 10, 2,
	60, 52, 44, 36, 28, 20, 12, 4, 62, 54, 46, 38, 30, 22, 14, 6,
}

var fpTable = [64]int{
	39, 7, 47, 15, 55, 23, 63, 31, 38, 6, 46, 14, 54, 22, 62, 30,
	37, 5, 45, 13, 53, 21, 61, 29, 36, 4, 44, 12, 52, 20, 60, 28,
	35, 3, 43, 11, 51, 19, 59, 27, 34, 2, 42, 10, 50, 18, 58, 26,
	33, 1, 41, 9, 49, 17, 57, 25, 32, 0, 40, 8, 48, 16, 56, 24,
}

var eTable = [48]int{
	31, 0, 1, 2, 3, 4, 3, 4, 5, 6, 7, 8,
	7, 8, 9, 10, 11, 12, 11, 12, 13, 14, 15, 16,
	15, 16, 17, 18, 19, 20, 19, 20, 21, 22, 23, 24,
	23, 24, 25, 26, 27, 28, 27, 28, 29, 30, 31, 0,
}

var pTable = [32]int{
	15, 6, 19, 20, 28, 11, 27, 16, 0, 14, 22, 25, 4, 17, 30, 9,
	1, 7, 23, 13, 31, 26, 2, 8, 18, 12, 29, 5, 21, 10, 3, 24,
}

var pc1Table = [56]int{
	56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17,
	9, 1, 58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35,
	62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21,
	13, 5, 60, 52, 44, 36, 28, 20, 12, 4, 27, 19, 11, 3,
}

var pc2Table = [48]int{
	13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9,
	22, 18, 11, 3, 25, 7, 15, 6, 26, 19, 12, 1,
	40, 51, 30, 36, 46, 54, 29, 39, 50, 44, 32, 46,
	43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31,
}

var shiftTable = [16]int{1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1}

var sBox = [8][4][16]int{
	{
		{14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7},
		{0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8},
		{4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0},
		{15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13},
	},
	{
		{15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10},
		{3, 13, 4, 7, 15, 2, 8, 14, 12, 0, 1, 10, 6, 9, 11, 5},
		{0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15},
		{13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9},
	},
	{
		{10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8},
		{13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1},
		{13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7},
		{1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12},
	},
	{
		{7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15},
		{13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9},
		{10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4},
		{3, 15, 0, 6, 10, 1, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14},
	},
	{
		{2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9},
		{14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6},
		{4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14},
		{11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3},
	},
	{
		{12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11},
		{10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8},
		{9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6},
		{4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13},
	},
	{
		{4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1},
		{13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6},
		{1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2},
		{6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12},
	},
	{
		{13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7},
		{1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2},
		{7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8},
		{2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11},
	},
}

// bitsFromBytesLSB 把字节流拆成位数组，每个字节从最低位开始取。
func bitsFromBytesLSB(data []byte) []int {
	out := make([]int, 0, len(data)*8)
	for _, b := range data {
		for i := 0; i < 8; i++ {
			out = append(out, int(b>>uint(i))&1)
		}
	}
	return out
}

// bytesFromBitsLSB 与 bitsFromBytesLSB 互逆。
func bytesFromBitsLSB(bits []int) []byte {
	out := make([]byte, len(bits)/8)
	for i := 0; i < len(out); i++ {
		var b byte
		for bit := 0; bit < 8; bit++ {
			b |= byte(bits[i*8+bit]&1) << uint(bit)
		}
		out[i] = b
	}
	return out
}

func permute(bits []int, table []int) []int {
	out := make([]int, len(table))
	for i, index := range table {
		out[i] = bits[index]
	}
	return out
}

func rotateLeft(values []int, n int) []int {
	out := make([]int, 0, len(values))
	out = append(out, values[n:]...)
	out = append(out, values[:n]...)
	return out
}

func subKeys(key []byte) [][48]int {
	bits := permute(bitsFromBytesLSB(key), pc1Table[:])
	left, right := bits[:28], bits[28:]
	keys := make([][48]int, 0, 16)
	for _, shift := range shiftTable {
		left = rotateLeft(left, shift)
		right = rotateLeft(right, shift)
		combined := append(append([]int{}, left...), right...)
		var sub [48]int
		copy(sub[:], permute(combined, pc2Table[:]))
		keys = append(keys, sub)
	}
	return keys
}

func feistel(right []int, sub [48]int) []int {
	expanded := permute(right, eTable[:])
	mixed := make([]int, 48)
	for i := range expanded {
		mixed[i] = expanded[i] ^ sub[i]
	}
	sBits := make([]int, 0, 32)
	for box := 0; box < 8; box++ {
		block := mixed[box*6 : box*6+6]
		row := block[0]*2 + block[5]
		col := block[1]*8 + block[2]*4 + block[3]*2 + block[4]
		value := sBox[box][row][col]
		sBits = append(sBits,
			(value>>3)&1, (value>>2)&1, (value>>1)&1, value&1)
	}
	return permute(sBits, pTable[:])
}

func desBlock(block []byte, keys [][48]int) []byte {
	bits := permute(bitsFromBytesLSB(block), ipTable[:])
	left, right := bits[:32], bits[32:]
	for _, key := range keys {
		f := feistel(right, key)
		next := make([]int, 32)
		for i := range f {
			next[i] = left[i] ^ f[i]
		}
		left, right = right, next
	}
	combined := append(append([]int{}, right...), left...)
	return bytesFromBitsLSB(permute(combined, fpTable[:]))
}

// DESEncrypt 使用 WakeUp 私有 DES 加密，调用方给出的 key 必须是 8 字节。
func DESEncrypt(plain []byte, key []byte) []byte {
	if len(key) != 8 {
		panic("wakeup: DES key must be 8 bytes")
	}
	keys := subKeys(key)
	paddedLen := (len(plain) &^ 7) + 8
	padLen := paddedLen - len(plain)
	padded := make([]byte, paddedLen)
	copy(padded, plain)
	for i := len(plain); i < paddedLen; i++ {
		padded[i] = 0
	}
	padded[(len(plain)&^7)+7] = byte(padLen)

	out := make([]byte, 0, paddedLen)
	for i := 0; i < paddedLen; i += 8 {
		out = append(out, desBlock(padded[i:i+8], keys)...)
	}
	return out
}

// DESDecrypt 解密 WakeUp 私有 DES 密文，密文长度必须是 8 的倍数。
func DESDecrypt(cipher, key []byte) ([]byte, error) {
	if len(key) != 8 {
		return nil, errBadKey
	}
	if len(cipher)%8 != 0 {
		return nil, errBadCipherLen
	}
	keys := subKeys(key)
	reversed := make([][48]int, len(keys))
	for i := range keys {
		reversed[i] = keys[len(keys)-1-i]
	}
	plain := make([]byte, 0, len(cipher))
	for i := 0; i < len(cipher); i += 8 {
		plain = append(plain, desBlock(cipher[i:i+8], reversed)...)
	}
	if len(plain) == 0 {
		return plain, nil
	}
	padLen := int(plain[len(plain)-1])
	if padLen > len(plain) {
		return nil, errBadPadding
	}
	return plain[:len(plain)-padLen], nil
}

func rev4(value int) int {
	return ((value & 1) << 3) | ((value & 2) << 1) | ((value & 4) >> 1) | ((value & 8) >> 3)
}

// NativeHexEncode 输出每个字节 4 个十六进制字符，半字节位序反转。
func NativeHexEncode(data []byte, addNewline bool) string {
	const hexDigits = "0123456789abcdef"
	out := make([]byte, 0, len(data)*4)
	for _, b := range data {
		low := rev4(int(b & 0x0F))
		high := rev4(int((b >> 4) & 0x0F))
		out = append(out, '0', hexDigits[low])
		out = append(out, '0', hexDigits[high])
	}
	if addNewline {
		out = append(out, '\n')
	}
	return string(out)
}

// NativeHexDecode 解析 NativeHexEncode 的输出，尾部不足 4 位的字符丢弃。
func NativeHexDecode(text string) ([]byte, error) {
	clean := text[:len(text)/4*4]
	out := make([]byte, 0, len(clean)/4)
	for i := 0; i < len(clean); i += 4 {
		lowNibble, err := hexValue(clean[i+1])
		if err != nil {
			return nil, err
		}
		highNibble, err := hexValue(clean[i+3])
		if err != nil {
			return nil, err
		}
		out = append(out, byte(rev4(lowNibble)|(rev4(highNibble)<<4)))
	}
	return out, nil
}

func hexValue(c byte) (int, error) {
	switch {
	case c >= '0' && c <= '9':
		return int(c - '0'), nil
	case c >= 'a' && c <= 'f':
		return int(c-'a') + 10, nil
	case c >= 'A' && c <= 'F':
		return int(c-'A') + 10, nil
	}
	return 0, errBadHex
}
