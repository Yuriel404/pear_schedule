package main

import (
	"sync"
	"time"
)

// limiter 是单 IP 的滑动窗口限流器。
//
// 只保留最近一分钟的请求时间戳，进程重启即归零：分享服务的流量很小，
// 不需要持久化，也不需要跨实例共享。
type limiter struct {
	mu     sync.Mutex
	events map[string][]time.Time
	lastGC time.Time
}

func newLimiter() *limiter {
	return &limiter{events: make(map[string][]time.Time), lastGC: time.Now()}
}

// allow 判断某个键在本分钟内是否还有配额。
func (l *limiter) allow(key string, perMinute int) bool {
	if perMinute <= 0 {
		perMinute = 1
	}
	now := time.Now()
	cutoff := now.Add(-time.Minute)
	l.mu.Lock()
	defer l.mu.Unlock()
	if now.Sub(l.lastGC) > 10*time.Minute {
		for k, values := range l.events {
			if len(values) == 0 || values[len(values)-1].Before(cutoff) {
				delete(l.events, k)
			}
		}
		l.lastGC = now
	}
	values := l.events[key]
	kept := values[:0]
	for _, at := range values {
		if at.After(cutoff) {
			kept = append(kept, at)
		}
	}
	if len(kept) >= perMinute {
		l.events[key] = kept
		return false
	}
	l.events[key] = append(kept, now)
	return true
}

// inflightGuard 防止同一 WakeUp 口令被并发重复解析：上游对同一口令的重复
// 请求没有意义，而且会放大被风控的概率。
type inflightGuard struct {
	mu   sync.Mutex
	busy map[string]time.Time
}

func newInflightGuard() *inflightGuard {
	return &inflightGuard{busy: make(map[string]time.Time)}
}

func (g *inflightGuard) tryStart(key string) bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	if started, ok := g.busy[key]; ok && time.Since(started) < 45*time.Second {
		return false
	}
	g.busy[key] = time.Now()
	return true
}

func (g *inflightGuard) done(key string) {
	g.mu.Lock()
	delete(g.busy, key)
	g.mu.Unlock()
}
