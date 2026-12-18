package main

import (
	"io/fs"
	"path/filepath"
	"runtime"
	"time"
)

type runtimeMetrics struct {
	UptimeSeconds  int64  `json:"uptimeSeconds"`
	GoVersion      string `json:"goVersion"`
	NumCPU         int    `json:"numCPU"`
	GOMAXPROCS     int    `json:"gomaxprocs"`
	Goroutines     int    `json:"goroutines"`
	HeapAllocBytes uint64 `json:"heapAllocBytes"`
	HeapInuseBytes uint64 `json:"heapInuseBytes"`
	SysBytes       uint64 `json:"sysBytes"`
	StackInuse     uint64 `json:"stackInuseBytes"`
	GCCount        uint32 `json:"gcCount"`
	DataDirFiles   int64  `json:"dataDirFiles"`
	DataDirBytes   int64  `json:"dataDirBytes"`
	ServerTime     int64  `json:"serverTime"`
}

// runtimeMetrics 返回 Go 运行时与数据目录占用的基础指标。
// 跨平台、只依赖标准库；线程与进程级 CPU 数据留给宿主机监控。
func (a *application) runtimeMetrics() runtimeMetrics {
	var memory runtime.MemStats
	runtime.ReadMemStats(&memory)
	files, bytes := directoryUsage(a.dataDir)
	return runtimeMetrics{
		UptimeSeconds:  int64(time.Since(a.started).Seconds()),
		GoVersion:      runtime.Version(),
		NumCPU:         runtime.NumCPU(),
		GOMAXPROCS:     runtime.GOMAXPROCS(0),
		Goroutines:     runtime.NumGoroutine(),
		HeapAllocBytes: memory.HeapAlloc,
		HeapInuseBytes: memory.HeapInuse,
		SysBytes:       memory.Sys,
		StackInuse:     memory.StackInuse,
		GCCount:        memory.NumGC,
		DataDirFiles:   files,
		DataDirBytes:   bytes,
		ServerTime:     time.Now().Unix(),
	}
}

func directoryUsage(root string) (int64, int64) {
	var files, bytes int64
	_ = filepath.WalkDir(root, func(_ string, entry fs.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if entry.IsDir() {
			return nil
		}
		info, infoErr := entry.Info()
		if infoErr != nil {
			return nil
		}
		files++
		bytes += info.Size()
		return nil
	})
	return files, bytes
}
