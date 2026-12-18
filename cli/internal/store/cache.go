package store

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"njust-cli/internal/model"
)

// ExamsPath 是考试缓存路径。
func (p *Paths) ExamsPath(term string) string {
	if term == "" {
		term = "latest"
	}
	return filepath.Join(p.CacheDir(), "exams-"+safeName(term)+".json")
}

// ScoresPath 是成绩缓存路径。
func (p *Paths) ScoresPath() string {
	return filepath.Join(p.CacheDir(), "scores.json")
}

// SaveExams 写入考试缓存。
func (p *Paths) SaveExams(term string, exams []model.Exam) error {
	if err := os.MkdirAll(p.CacheDir(), 0o700); err != nil {
		return err
	}
	if term == "" && len(exams) > 0 {
		term = exams[0].Term
	}
	return writeJSONAtomic(p.ExamsPath(term), exams, 0o600)
}

// LoadExams 读取考试缓存（term 为空时读最近一份）。
func (p *Paths) LoadExams(term string) ([]model.Exam, error) {
	path := p.ExamsPath(term)
	if term == "" {
		entries, err := os.ReadDir(p.CacheDir())
		if err != nil {
			return nil, fmt.Errorf("本地还没有考试缓存")
		}
		var newest string
		var newestTime = int64(0)
		for _, e := range entries {
			if len(e.Name()) < 6 || e.Name()[:6] != "exams-" {
				continue
			}
			info, err := e.Info()
			if err != nil {
				continue
			}
			if info.ModTime().Unix() > newestTime {
				newest, newestTime = e.Name(), info.ModTime().Unix()
			}
		}
		if newest == "" {
			return nil, fmt.Errorf("本地还没有考试缓存")
		}
		path = filepath.Join(p.CacheDir(), newest)
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("本地还没有考试缓存，先运行 njust-cli sync")
	}
	var exams []model.Exam
	if err := json.Unmarshal(data, &exams); err != nil {
		return nil, fmt.Errorf("考试缓存格式错误：%w", err)
	}
	return exams, nil
}

// SaveSemesterStart 把某个学期的第 1 周周一写入本地校历缓存。
func (p *Paths) SaveSemesterStart(term, startDate string) error {
	if term == "" || startDate == "" {
		return nil
	}
	catalog, err := p.LoadSemesterDates()
	if err != nil || catalog == nil {
		catalog = &model.SemesterDates{Schema: "njust.semester_dates/v1"}
	}
	found := false
	for i := range catalog.Semesters {
		if catalog.Semesters[i].Term == term {
			catalog.Semesters[i].StartDate = startDate
			found = true
			break
		}
	}
	if !found {
		catalog.Semesters = append(catalog.Semesters, model.SemesterDate{Term: term, StartDate: startDate})
	}
	catalog.UpdatedAt = time.Now().In(time.FixedZone("CST", 8*3600)).Format(time.RFC3339)
	return p.SaveSemesterDates(catalog)
}

// ListScheduleTerms 列出本地已缓存的学期（按学期名倒序）。
func (p *Paths) ListScheduleTerms() ([]string, error) {
	entries, err := os.ReadDir(p.CacheDir())
	if err != nil {
		return nil, err
	}
	var terms []string
	for _, entry := range entries {
		name := entry.Name()
		if !strings.HasPrefix(name, "schedule-") || !strings.HasSuffix(name, ".json") {
			continue
		}
		term := strings.TrimSuffix(strings.TrimPrefix(name, "schedule-"), ".json")
		if term != "" {
			terms = append(terms, term)
		}
	}
	sort.Sort(sort.Reverse(sort.StringSlice(terms)))
	return terms, nil
}

func (p *Paths) SaveScores(scores []model.Score) error {
	if err := os.MkdirAll(p.CacheDir(), 0o700); err != nil {
		return err
	}
	return writeJSONAtomic(p.ScoresPath(), scores, 0o600)
}

// LoadScores 读取成绩缓存。
func (p *Paths) LoadScores() ([]model.Score, error) {
	data, err := os.ReadFile(p.ScoresPath())
	if err != nil {
		return nil, fmt.Errorf("本地还没有成绩缓存，先运行 njust-cli sync")
	}
	var scores []model.Score
	if err := json.Unmarshal(data, &scores); err != nil {
		return nil, fmt.Errorf("成绩缓存格式错误：%w", err)
	}
	return scores, nil
}
