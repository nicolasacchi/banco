package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"banco/contract"
)

func TestContractListsTheExamCommands(t *testing.T) {
	c, err := contract.Parse()
	if err != nil {
		t.Fatal(err)
	}
	want := map[string][2]string{
		"exams list":         {"GET", "/api/v1/subjects/:subject/exams"},
		"exam open":          {"GET", "/api/v1/exams/:key"},
		"exam submit":        {"POST", "/api/v1/exams/submit"},
		"exam status":        {"GET", "/api/v1/exam-revisions/:revision"},
		"exam shots":         {"GET", "/api/v1/exam-revisions/:revision/shots"},
		"exam-review open":   {"GET", "/api/v1/exam-revisions/:revision/review"},
		"exam-review submit": {"POST", "/api/v1/exam-revisions/:revision/review"},
	}
	for _, cmd := range c.Commands {
		w, ok := want[cmd.Name]
		if !ok {
			continue
		}
		delete(want, cmd.Name)
		if cmd.Local || cmd.Method == nil || cmd.Path == nil || *cmd.Method != w[0] || *cmd.Path != w[1] {
			t.Errorf("%s: want %v, got %v %v", cmd.Name, w, cmd.Method, cmd.Path)
		}
	}
	if len(want) != 0 {
		t.Errorf("not in the contract: %v", want)
	}
}

func TestExamCommandsTakeTheirArguments(t *testing.T) {
	srv, r := recordingServer(t)
	cases := []struct {
		args        []string
		path, query string
	}{
		{[]string{"exams", "list", "--subject", "law_economics"}, "/api/v1/subjects/law_economics/exams", ""},
		{[]string{"exam", "open", "computer_science.prova-2"}, "/api/v1/exams/computer_science.prova-2", ""},
		{[]string{"exam", "status", "12"}, "/api/v1/exam-revisions/12", ""},
		{[]string{"exam-review", "open", "12"}, "/api/v1/exam-revisions/12/review", ""},
		{[]string{"exam-review", "open", "12", "--blind"}, "/api/v1/exam-revisions/12/review", "blind=1"},
	}
	for _, c := range cases {
		*r = recorded{}
		res := runCLI(t, srv.URL, envToken("tok"), c.args...)
		if res.exit != 0 || r.method != "GET" || r.path != c.path || r.query != c.query {
			t.Errorf("%v: exit %d, sent %s %s?%s, stderr %s", c.args, res.exit, r.method, r.path, r.query, res.stderr)
		}
	}
	for _, args := range [][]string{{"exams", "list"}, {"exam", "open", "math.verifica-1"}, {"exam", "open", "math.prova-10"}, {"exam", "status", "abc"}, {"exam", "submit"}, {"exam", "shots"},
		{"exam-review", "open", "x", "--blind"}, {"exam-review", "submit", "12"}} {
		*r = recorded{}
		res := runCLI(t, srv.URL, envToken("tok"), args...)
		if res.exit == 0 || r.method != "" {
			t.Errorf("%v: exit %d, reached the server %q", args, res.exit, r.method)
		}
	}
}

func TestExamSubmitSendsTheFileWithItsBase(t *testing.T) {
	srv, r := recordingServer(t)
	file := filepath.Join(t.TempDir(), "paper.json")
	if err := os.WriteFile(file, []byte(`{"key":"math.prova-1","title_it":"Prova 1 <facile>"}`), 0o600); err != nil {
		t.Fatal(err)
	}
	res := runCLI(t, srv.URL, envToken("tok"), "exam", "submit", file, "--dry-run")
	if res.exit != 0 || r.method != "POST" || r.path != "/api/v1/exams/submit" || r.dry != "1" {
		t.Fatalf("dry run: exit %d, sent %+v, stderr %s", res.exit, *r, res.stderr)
	}
	var sent struct {
		Base *int           `json:"base"`
		Exam map[string]any `json:"exam"`
	}
	if err := json.Unmarshal([]byte(r.body), &sent); err != nil {
		t.Fatal(err)
	}
	if sent.Base != nil || sent.Exam["title_it"] != "Prova 1 <facile>" {
		t.Errorf("sent %s", r.body)
	}
	*r = recorded{}
	res = runCLI(t, srv.URL, envToken("tok"), "exam", "submit", file, "--base", "41")
	if res.exit != 0 || r.dry != "" || !strings.Contains(r.body, `"base":41`) {
		t.Errorf("exit %d, sent %+v", res.exit, *r)
	}
	for name, text := range map[string]string{"key.json": `{"key":"math.x"}`, "broken.json": `{`} {
		bad := filepath.Join(t.TempDir(), name)
		if err := os.WriteFile(bad, []byte(text), 0o600); err != nil {
			t.Fatal(err)
		}
		*r = recorded{}
		if res := runCLI(t, srv.URL, envToken("tok"), "exam", "submit", bad); res.exit != ExitValidation || r.method != "" {
			t.Errorf("%s: exit %d, reached the server %q", name, res.exit, r.method)
		}
	}
	if res := runCLI(t, srv.URL, envToken("tok"), "exam", "submit", file, "--base", "abc"); res.exit != ExitUsage {
		t.Errorf("a base that is no number: exit %d", res.exit)
	}
}

func TestExamReviewSubmitWrapsTheReview(t *testing.T) {
	srv, r := recordingServer(t)
	file := filepath.Join(t.TempDir(), "review.json")
	if err := os.WriteFile(file, []byte(`{"schema":"banco.exam_review/1","revision":12}`), 0o600); err != nil {
		t.Fatal(err)
	}
	res := runCLI(t, srv.URL, envToken("tok"), "exam-review", "submit", "12", "--file", file)
	if res.exit != 0 || r.method != "POST" || r.path != "/api/v1/exam-revisions/12/review" || !strings.Contains(r.body, `"review":{`) {
		t.Errorf("exit %d, sent %+v, stderr %s", res.exit, *r, res.stderr)
	}
}

func TestExamShotsWritesThePieces(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		w.Header().Set("X-Banco-Contract", contract.Digest())
		if strings.HasSuffix(req.URL.Path, "/shots") {
			_, _ = w.Write([]byte(`{"revision_id":12,"exam":"math.prova-1","status":"passed","errors":[],"shots":[{"viewport":"390x844-cream","piece":1,"width":390,"available":true,"path":"/api/v1/exam-revisions/12/shots/aa"},{"viewport":"1280x900-cream","piece":2,"width":1280,"available":false,"path":"/x"}]}`))
			return
		}
		_, _ = w.Write([]byte("RIFF-" + filepath.Base(req.URL.Path)))
	}))
	t.Cleanup(srv.Close)
	dir := t.TempDir()
	res := runCLI(t, srv.URL, envToken("tok"), "exam", "shots", "12", "--dir", dir)
	if res.exit != 0 || !strings.Contains(res.stdout, `"removed_by_purge":1`) {
		t.Fatalf("exit %d, stdout %s, stderr %s", res.exit, res.stdout, res.stderr)
	}
	if data, err := os.ReadFile(filepath.Join(dir, "rev12_390_01.webp")); err != nil || string(data) != "RIFF-aa" {
		t.Errorf("the piece was not written: %v %q", err, data)
	}
}
