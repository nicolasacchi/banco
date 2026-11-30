package main

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"banco/contract"
)

// runQuick runs the CLI against baseURL with a retry wait of a millisecond.
func runQuick(t *testing.T, baseURL string, args ...string) result {
	t.Helper()
	var out, errb bytes.Buffer
	e := &env{stdout: &out, stderr: &errb, getenv: func(string) string { return "" }}
	e.client = func() *client {
		return &client{baseURL: baseURL, http: &http.Client{Timeout: 5 * time.Second}, tokens: envToken("tok"), busyBase: time.Millisecond}
	}
	code := runWith(args, e)
	return result{code, out.String(), errb.String()}
}

const busyBody = `{"code":"E-BUSY","field":"database","message":"the database is busy","next":"retry in 5 s","retry_after":5}`

// D-413: the server's database was locked by another writer (503 E-BUSY, nothing stored): the CLI sends the request again, three times at most.
func TestBusyAnswerIsRetriedThenSucceeds(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		w.Header().Set("X-Banco-Contract", contract.Digest())
		if atomic.AddInt32(&calls, 1) <= 2 {
			w.WriteHeader(503)
			_, _ = w.Write([]byte(busyBody))
			return
		}
		_, _ = w.Write([]byte(`{"revision_id":12,"status":"passed"}`))
	}))
	t.Cleanup(srv.Close)
	res := runQuick(t, srv.URL, "lesson", "status", "12")
	if res.exit != 0 || atomic.LoadInt32(&calls) != 3 || !strings.Contains(res.stdout, `"status":"passed"`) {
		t.Fatalf("exit %d after %d calls (want 3): stdout %s stderr %s", res.exit, calls, res.stdout, res.stderr)
	}
	if strings.Contains(res.stderr, "E-BUSY") {
		t.Errorf("a request that succeeded after two busy answers reports no error: %s", res.stderr)
	}
}

func TestBusyAnswerThatStaysIsReportedPlainly(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		w.Header().Set("X-Banco-Contract", contract.Digest())
		atomic.AddInt32(&calls, 1)
		w.WriteHeader(503)
		_, _ = w.Write([]byte(busyBody))
	}))
	t.Cleanup(srv.Close)
	res := runQuick(t, srv.URL, "lesson", "status", "12")
	if res.exit != ExitServer || atomic.LoadInt32(&calls) != busyAttempts {
		t.Fatalf("exit %d after %d calls, want %d calls", res.exit, calls, busyAttempts)
	}
	for _, want := range []string{`"code":"E-BUSY"`, "stayed busy for 4 tries", "nothing was stored", `"retry_after":5`} {
		if !strings.Contains(res.stderr, want) {
			t.Errorf("the report lacks %q: %s", want, res.stderr)
		}
	}
	if strings.Contains(res.stderr, "E-NETWORK") {
		t.Errorf("a busy database is not a network error: %s", res.stderr)
	}
}

func TestOtherUnavailableAnswersAreNotRetried(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		w.Header().Set("X-Banco-Contract", contract.Digest())
		atomic.AddInt32(&calls, 1)
		w.WriteHeader(503)
		_, _ = w.Write([]byte(`{"code":"E-CHROME-UNAVAILABLE","field":"chrome","message":"Chrome did not answer","next":"retry in 30 s"}`))
	}))
	t.Cleanup(srv.Close)
	res := runQuick(t, srv.URL, "lesson", "status", "12")
	if res.exit == 0 || atomic.LoadInt32(&calls) != 1 {
		t.Errorf("exit %d after %d calls: only E-BUSY is sent again", res.exit, calls)
	}
}

func TestBusyBackoffDoubles(t *testing.T) {
	c := &client{}
	got := []time.Duration{c.busyDelay(1), c.busyDelay(2), c.busyDelay(3)}
	if got[0] != time.Second || got[1] != 2*time.Second || got[2] != 4*time.Second {
		t.Errorf("backoff %v, want 1s 2s 4s", got)
	}
}
