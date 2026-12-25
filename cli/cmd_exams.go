package main

import (
	"encoding/json"
	"flag"
	"io"
	"net/url"
	"os"
	"regexp"
	"strconv"
	"strings"
)

// The exam papers (D-436): list a subject's papers, open one, submit a revision, read its state, review it. None of these commands decides anything: the
// author and the reviewer stop at awaiting_teacher, the teacher approves the paper (firm rule 2).

var examKeyRe = regexp.MustCompile(`^[a-z_]+\.prova-[1-9]$`)

func runExamsList(e *env, args []string) error {
	fs := flag.NewFlagSet("exams list", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	subject := fs.String("subject", "", "subject key, for example math")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	if !subjectRe.MatchString(*subject) || len(pos) != 0 {
		return newErr(ExitUsage, "E-USAGE", "subject", "give --subject KEY (a subject key such as math)", "banco exams list --subject math")
	}
	return send(e, "exams list", "GET", "/api/v1/subjects/"+url.PathEscape(*subject)+"/exams", nil, false)
}

func runExamOpen(e *env, args []string) error {
	return runKeyed(e, keyedCommand{"exam open", "/api/v1/exams/", "", "", examKeyRe, "key", "the key of a paper such as math.prova-1", "banco exam open math.prova-1"}, args)
}

// exam submit FILE [--base REV] [--dry-run]: the file is banco.exam/1, its key names the paper.
func runExamSubmit(e *env, args []string) error {
	fs := flag.NewFlagSet("exam submit", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	baseFlag := fs.String("base", "", "the revision the file is based on (a new paper has none)")
	dry := fs.Bool("dry-run", false, "check and store nothing")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	const next = "banco exam submit math.prova-1.json --dry-run"
	if len(pos) != 1 {
		return newErr(ExitUsage, "E-USAGE", "file", "exam submit takes one file (banco.exam/1)", next)
	}
	raw, err := os.ReadFile(pos[0])
	if err != nil {
		return newErr(ExitUsage, "E-USAGE", "file", "cannot read "+pos[0]+": "+err.Error(), next)
	}
	var doc struct {
		Key string `json:"key"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		return newErr(ExitValidation, "E-FILES", "file", pos[0]+" is not a JSON object: "+err.Error(), "fix the file")
	}
	if !examKeyRe.MatchString(doc.Key) {
		return newErr(ExitValidation, "E-FILES", "key", pos[0]+` has no valid "key" (SUBJECT.prova-N, such as math.prova-1)`, next)
	}
	var base any
	if text := strings.TrimSpace(*baseFlag); text != "" {
		n, err := strconv.Atoi(text)
		if err != nil || n < 1 {
			return newErr(ExitUsage, "E-USAGE", "base", "the base is a revision id (a number)", next)
		}
		base = n
	}
	payload, err := json.Marshal(map[string]any{"base": base, "exam": json.RawMessage(raw)})
	if err != nil {
		return newErr(ExitValidation, "E-FILES", "file", err.Error(), "fix the file")
	}
	return send(e, "exam submit", "POST", "/api/v1/exams/submit", payload, *dry)
}

func runExamStatus(e *env, args []string) error {
	return runKeyed(e, keyedCommand{"exam status", "/api/v1/exam-revisions/", "", "", idRe, "revision", "a revision id (a number)", "banco exam status REV"}, args)
}

// exam-review open REV [--blind]: --blind is the paper as the student gets it, without solutions, to answer first.
func runExamReviewOpen(e *env, args []string) error {
	fs := flag.NewFlagSet("exam-review open", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	blind := fs.Bool("blind", false, "the paper without its solutions, to answer it first")
	fs.Bool("json", false, "JSON output (the default)")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	if len(pos) != 1 || !idRe.MatchString(pos[0]) {
		return newErr(ExitUsage, "E-USAGE", "revision", "exam-review open takes one argument: a revision id (a number)", "banco exam-review open REV --blind")
	}
	path := "/api/v1/exam-revisions/" + pos[0] + "/review"
	if *blind {
		path += "?blind=1"
	}
	return send(e, "exam-review open", "GET", path, nil, false)
}

func runExamReviewSubmit(e *env, args []string) error {
	return runKeyed(e, keyedCommand{"exam-review submit", "/api/v1/exam-revisions/", "/review", "review", idRe, "revision", "a revision id (a number)", "banco exam-review submit REV --file review.json"}, args)
}
