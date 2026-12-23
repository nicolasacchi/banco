package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

// The course formats of Phase 1b (D-223..D-232): course maps, lessons, lesson reviews, topics and
// the practice progress. None of these commands decides anything: the teacher approves topics and
// opens the course in the browser (firm rule 2). The contract lists all twelve.

var lessonKeyRe = regexp.MustCompile(`^(ripasso|ponte|lezione|extra)\.[a-z_]+\.[a-z0-9]+(-[a-z0-9]+)*$`)

// the further states of a card in the render check's shots (D-311), part of a file name
var shotStateRe = regexp.MustCompile(`^(ex[0-9]+|open|tr|ex[0-9]+-open|ex[0-9]+-tr)$`)

func runCourseOpen(e *env, a []string) error {
	return runSubject(e, subjectCommands["course open"], a)
}
func runCourseSubmit(e *env, a []string) error {
	return runSubject(e, subjectCommands["course submit"], a)
}
func runLessonsList(e *env, a []string) error {
	return runSubject(e, subjectCommands["lessons list"], a)
}
func runTopicsList(e *env, a []string) error {
	return runSubject(e, subjectCommands["topics list"], a)
}

// A lesson folder holds lesson.md and .base (the revision it is based on). `lesson open` writes both;
// `lesson submit` reads them and, after a stored revision, writes the new .base.
const lessonFile = "lesson.md"
const baseFile = ".base"

var frontKeyRe = regexp.MustCompile(`(?m)^key:\s*["']?([^"'\s]+)["']?\s*$`)

func runLessonOpen(e *env, args []string) error {
	fs := flag.NewFlagSet("lesson open", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	dir := fs.String("dir", "", "folder for lesson.md (default $TMPDIR/banco-work/lesson-KEY)")
	schema := fs.String("schema", "", "2: write the banco.lesson/2 draft (the converted draft of the latest lesson/1 revision, D-245); default: the latest revision as it is")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	if *schema != "" && *schema != "2" {
		return newErr(ExitUsage, "E-USAGE", "schema", "--schema takes 2 (banco.lesson/2); without it you get the latest revision as it is", "banco lesson open ripasso.math.linear-equations-integer --schema 2")
	}
	const next = "banco lesson open ripasso.math.linear-equations-integer"
	if len(pos) != 1 || !lessonKeyRe.MatchString(pos[0]) {
		return newErr(ExitUsage, "E-USAGE", "lesson", "lesson open takes one lesson key such as ripasso.math.linear-equations-integer", next)
	}
	key := pos[0]
	target := *dir
	if target == "" {
		target = filepath.Join(os.TempDir(), "banco-work", "lesson-"+key)
	}
	if entries, err := os.ReadDir(target); err == nil {
		for _, ent := range entries {
			if ent.Name() != lessonFile && ent.Name() != baseFile {
				return newErr(ExitUsage, "E-USAGE", "dir", target+" holds "+ent.Name()+" and is not a lesson folder", "banco lesson open "+key+" --dir OTHER")
			}
		}
	}
	path := "/api/v1/lessons/" + url.PathEscape(key)
	if *schema != "" {
		path += "?schema=" + url.QueryEscape(*schema)
	}
	body, err := e.client().do("lesson open", "GET", path)
	if err != nil {
		return err
	}
	var answer struct {
		Lesson   string            `json:"lesson"`
		Kind     string            `json:"kind"`
		Subject  string            `json:"subject"`
		Files    map[string]string `json:"files"`
		Latest   json.RawMessage   `json:"latest"`
		Reviews  json.RawMessage   `json:"reviews"`
		Comments json.RawMessage   `json:"teacher_comments"`
		Next     string            `json:"next"`
	}
	if err := json.Unmarshal(body, &answer); err != nil {
		return newErr(ExitServer, "E-HTTP", "", "the server's answer is not JSON: "+err.Error(), "banco health")
	}
	text, ok := answer.Files[lessonFile]
	if !ok {
		return newErr(ExitServer, "E-HTTP", "files", "the server sent no lesson.md", "banco health")
	}
	var latest struct {
		RevisionID int `json:"revision_id"`
	}
	_ = json.Unmarshal(answer.Latest, &latest)
	if err := writeFile(filepath.Join(target, lessonFile), []byte(text)); err != nil {
		return err
	}
	if err := writeFile(filepath.Join(target, baseFile), []byte(strconv.Itoa(latest.RevisionID)+"\n")); err != nil {
		return err
	}
	out := map[string]any{
		"lesson": answer.Lesson, "kind": answer.Kind, "subject": answer.Subject, "dir": target, "latest": answer.Latest,
		"reviews": answer.Reviews, "teacher_comments": answer.Comments,
		"next": "edit " + filepath.Join(target, lessonFile) + ", then banco lesson submit " + target + " --dry-run",
	}
	if root := gitRootAbove(target); root != "" {
		out["warning"] = "the folder " + target + " is inside the git work tree " + root + ": nothing of the work may be committed there; use --dir OUTSIDE/lesson and delete this folder"
	}
	return json.NewEncoder(e.stdout).Encode(out)
}

func runLessonSubmit(e *env, args []string) error {
	fs := flag.NewFlagSet("lesson submit", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	baseFlag := fs.String("base", "", "the revision the folder is based on (default: DIR/.base)")
	dry := fs.Bool("dry-run", false, "validate and store nothing")
	allowReserved := fs.Bool("allow-reserved", false, "with --dry-run: let a reserved or draft piece pass (a warning per use); such a lesson is never stored")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	const next = "banco lesson submit DIR --dry-run"
	if *allowReserved && !*dry {
		return newErr(ExitUsage, "E-USAGE", "allow-reserved", "--allow-reserved only works together with --dry-run: a lesson with a reserved piece is never stored", next)
	}
	if len(pos) != 1 {
		return newErr(ExitUsage, "E-USAGE", "dir", "lesson submit takes exactly one folder with lesson.md", next)
	}
	dir := pos[0]
	raw, err := os.ReadFile(filepath.Join(dir, lessonFile))
	if err != nil {
		return newErr(ExitUsage, "E-USAGE", "dir", "cannot read "+filepath.Join(dir, lessonFile)+": "+err.Error(), next)
	}
	front := string(raw)
	if i := strings.Index(front[min(4, len(front)):], "\n---"); strings.HasPrefix(front, "---") && i >= 0 {
		front = front[:i+4]
	}
	m := frontKeyRe.FindStringSubmatch(front)
	if m == nil || !lessonKeyRe.MatchString(m[1]) {
		return newErr(ExitValidation, "E-LESSON-PARSE", "key", "lesson.md has no valid key: in its front matter (a lesson key such as ripasso.math.linear-equations-integer)", next)
	}
	var base any
	baseText := strings.TrimSpace(*baseFlag)
	if baseText == "" {
		if saved, err := os.ReadFile(filepath.Join(dir, baseFile)); err == nil {
			baseText = strings.TrimSpace(string(saved))
		}
	}
	if baseText != "" {
		n, err := strconv.Atoi(baseText)
		if err != nil {
			return newErr(ExitUsage, "E-USAGE", "base", "the base is a revision id (a number)", next)
		}
		base = n
	}
	payload, _ := json.Marshal(map[string]any{"lesson": m[1], "base": base, "files": map[string]string{lessonFile: string(raw)}})
	headers := map[string]string{}
	if *dry {
		headers["X-Banco-Dry-Run"] = "1"
		if *allowReserved {
			headers["X-Banco-Allow-Reserved"] = "1"
		}
	}
	out, err := e.client().doWith("lesson submit", "POST", "/api/v1/lessons/submit", payload, headers)
	if err != nil {
		return dryRunAnswer(err, *dry)
	}
	if !*dry {
		var answer struct {
			RevisionID int `json:"revision_id"`
		}
		if json.Unmarshal(out, &answer) == nil && answer.RevisionID != 0 {
			_ = os.WriteFile(filepath.Join(dir, baseFile), []byte(strconv.Itoa(answer.RevisionID)+"\n"), 0o644)
		}
	}
	_, err = e.stdout.Write(append(out, '\n'))
	return err
}

func runLessonStatus(e *env, args []string) error {
	return runKeyed(e, keyedCommand{"lesson status", "/api/v1/lesson-revisions/", "", "", idRe, "revision", "a revision id (a number)", "banco lesson status REV"}, args)
}

// lesson render REV --retry: draw a lesson revision's render again without a new revision (D-402). The server allows it only when the latest render failed on
// its time limits alone (`lesson status` says so: timeout_only); anything else is E-RETRY-REFUSED. --retry is required: the render runs by itself at submit.
func runLessonRender(e *env, args []string) error {
	fs := flag.NewFlagSet("lesson render", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	retry := fs.Bool("retry", false, "draw the render again (only a render that failed on the server's time limits alone)")
	dry := fs.Bool("dry-run", false, "check that a retry is allowed and queue nothing")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	const next = "banco lesson render REV --retry"
	if len(pos) != 1 || !idRe.MatchString(pos[0]) {
		return newErr(ExitUsage, "E-USAGE", "revision", "lesson render takes one argument: a revision id (a number)", next)
	}
	if !*retry {
		return newErr(ExitUsage, "E-USAGE", "retry", "lesson render only draws again a render that failed on the server's time limits alone: give --retry (the render runs by itself when a lesson is submitted; banco lesson status "+pos[0]+" tells whether it timed out)", next)
	}
	return send(e, "lesson render", "POST", "/api/v1/lesson-revisions/"+url.PathEscape(pos[0])+"/render", nil, *dry)
}

// lesson shots REV --dir D: the screenshots of the render check (D-249, A12.2), one WebP per card and viewport, so that
// a multimodal reviewer looks at every card. Files are named revREV-card-NN_WIDTHxHEIGHT-theme.webp (card-00 is the cover, with the lesson's hero figure); a further
// state of a card (D-311: another exercise of «Prova tu», the closed parts opened) is revREV-card-NN-STATE_WIDTHxHEIGHT-theme.webp. The revision is in the name (D-413), so
// the shots of two revisions in one folder never overwrite each other.
func runLessonShots(e *env, args []string) error {
	fs := flag.NewFlagSet("lesson shots", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	dir := fs.String("dir", "", "folder for the images (default $TMPDIR/banco-work/lesson-shots-REV); the files are named revREV-card-NN_..., so a folder may be shared by revisions")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	const next = "banco lesson shots 12 --dir /tmp/shots"
	if len(pos) != 1 || !idRe.MatchString(pos[0]) {
		return newErr(ExitUsage, "E-USAGE", "revision", "lesson shots takes one argument: a revision id (a number)", next)
	}
	rev := pos[0]
	target := *dir
	if target == "" {
		target = filepath.Join(os.TempDir(), "banco-work", "lesson-shots-"+rev)
	}
	body, err := e.client().do("lesson shots", "GET", "/api/v1/lesson-revisions/"+rev+"/shots")
	if err != nil {
		return err
	}
	var list struct {
		Status string          `json:"status"`
		Errors json.RawMessage `json:"errors"`
		Shots  []struct {
			Card      int    `json:"card"`
			State     string `json:"state"`
			Viewport  string `json:"viewport"`
			Sha256    string `json:"sha256"`
			Available bool   `json:"available"`
			Path      string `json:"path"`
		} `json:"shots"`
	}
	if err := json.Unmarshal(body, &list); err != nil {
		return newErr(ExitServer, "E-HTTP", "", "the server's answer is not JSON: "+err.Error(), "banco health")
	}
	files := []map[string]any{}
	missing := 0
	for _, s := range list.Shots {
		if !s.Available {
			missing++
			continue
		}
		data, err := e.client().do("lesson shots", "GET", s.Path)
		if err != nil {
			return err
		}
		name := fmt.Sprintf("rev%s-card-%02d_%s.webp", rev, s.Card, s.Viewport)
		file := map[string]any{"card": s.Card, "viewport": s.Viewport}
		if s.State != "" {
			if !shotStateRe.MatchString(s.State) {
				return newErr(ExitServer, "E-HTTP", "state", "the server named a shot state "+strconv.Quote(s.State)+" that is not exN, open, tr, exN-open or exN-tr", "banco health")
			}
			name = fmt.Sprintf("rev%s-card-%02d-%s_%s.webp", rev, s.Card, s.State, s.Viewport)
			file["state"] = s.State
		}
		if err := writeFile(filepath.Join(target, name), data); err != nil {
			return err
		}
		file["file"] = filepath.Join(target, name)
		files = append(files, file)
	}
	out := map[string]any{
		"revision": rev, "dir": target, "status": list.Status, "errors": list.Errors, "files": files, "removed_by_purge": missing,
		"next": "look at every file, card by card (390 px is the phone), and write the review: banco lesson-review open " + rev,
	}
	if root := gitRootAbove(target); root != "" {
		out["warning"] = "the folder " + target + " is inside the git work tree " + root + ": nothing of the work may be committed there; use --dir OUTSIDE/shots and delete it after"
	}
	return json.NewEncoder(e.stdout).Encode(out)
}

func runLessonReviewOpen(e *env, args []string) error {
	return runKeyed(e, keyedCommand{"lesson-review open", "/api/v1/lesson-revisions/", "/review", "", idRe, "revision", "a revision id (a number)", "banco lesson-review open REV"}, args)
}
func runLessonReviewSubmit(e *env, args []string) error {
	return runKeyed(e, keyedCommand{"lesson-review submit", "/api/v1/lesson-revisions/", "/review", "review", idRe, "revision", "a revision id (a number)", "banco lesson-review submit REV --file review.json"}, args)
}
func runTopicOpen(e *env, args []string) error {
	// the API opens a topic by key only (GET /api/v1/topics/:topic); a revision number gets a clear answer instead of a key error
	if len(args) == 1 && idRe.MatchString(args[0]) {
		return newErr(ExitUsage, "E-USAGE", "topic", "topic open takes a topic key, not a revision number: the server has no route that opens a topic by revision", "banco topic open ripasso.math.linear-equations-integer shows latest.revision_id and approved_revision_id of the key")
	}
	return runKeyed(e, keyedCommand{"topic open", "/api/v1/topics/", "", "", lessonKeyRe, "topic", "a topic key such as ripasso.math.linear-equations-integer", "banco topic open ripasso.math.linear-equations-integer"}, args)
}

// runTopicSubmit sends topic.json; the topic key comes from the file's "key".
func runTopicSubmit(e *env, args []string) error {
	fs := flag.NewFlagSet("topic submit", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	dry := fs.Bool("dry-run", false, "validate and store nothing")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	const next = "banco topic submit topic.json --dry-run"
	if len(pos) != 1 {
		return newErr(ExitUsage, "E-USAGE", "file", "topic submit takes exactly one JSON file", next)
	}
	raw, err := os.ReadFile(pos[0])
	if err != nil {
		return newErr(ExitUsage, "E-USAGE", "file", "cannot read "+pos[0]+": "+err.Error(), next)
	}
	var doc map[string]any
	if err := json.Unmarshal(raw, &doc); err != nil {
		return newErr(ExitValidation, "E-FILES", "file", pos[0]+" is not a JSON object: "+err.Error(), "fix the file")
	}
	key, _ := doc["key"].(string)
	if !lessonKeyRe.MatchString(key) {
		return newErr(ExitValidation, "E-FILES", "key", "the file has no valid \"key\" (a topic key such as ripasso.math.linear-equations-integer)", next)
	}
	payload, _ := json.Marshal(map[string]any{"topic": doc})
	return send(e, "topic submit", "POST", "/api/v1/topics/"+url.PathEscape(key), payload, *dry)
}

// runPracticeProgress prints the derived state of every skill of a subject for the official
// student, or for a trial student with --student KEY. It carries no student text (D-064).
func runPracticeProgress(e *env, args []string) error {
	fs := flag.NewFlagSet("practice progress", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	subject := fs.String("subject", "", "subject key, for example math")
	student := fs.String("student", "", "a trial student key (default: the official student)")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	const next = "banco practice progress --subject math"
	if !subjectRe.MatchString(*subject) {
		return newErr(ExitUsage, "E-USAGE", "subject", "give --subject KEY (a subject key such as math)", next)
	}
	if len(pos) != 0 {
		return newErr(ExitUsage, "E-USAGE", "args", "practice progress takes no positional argument", next)
	}
	path := "/api/v1/subjects/" + url.PathEscape(*subject) + "/practice/progress"
	if *student != "" {
		if !studentKeyRe.MatchString(*student) {
			return newErr(ExitUsage, "E-USAGE", "student", "--student is a student key such as trial-1", next)
		}
		path += "?" + url.Values{"student": {*student}}.Encode()
	}
	return send(e, "practice progress", "GET", path, nil, false)
}

// keyedCommand is a command on one thing named by a positional argument: a lesson revision, a
// topic. member "" reads; otherwise --file is wrapped as {member: document} and sent.
type keyedCommand struct {
	name, prefix, suffix, member string
	re                           *regexp.Regexp
	field, what, next            string
}

func runKeyed(e *env, c keyedCommand, args []string) error {
	fs := flag.NewFlagSet(c.name, flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	file := fs.String("file", "", "the JSON file to send")
	dry := fs.Bool("dry-run", false, "check and store nothing")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	if len(pos) != 1 || !c.re.MatchString(pos[0]) {
		return newErr(ExitUsage, "E-USAGE", c.field, c.name+" takes one argument: "+c.what, c.next)
	}
	path := c.prefix + url.PathEscape(pos[0]) + c.suffix
	if c.member == "" {
		if *file != "" || *dry {
			return newErr(ExitUsage, "E-USAGE", "args", c.name+" reads: --file and --dry-run are for submit", c.next)
		}
		return send(e, c.name, "GET", path, nil, false)
	}
	payload, err := fileBody(*file, c.member, c.next)
	if err != nil {
		return err
	}
	return send(e, c.name, "POST", path, payload, *dry)
}
