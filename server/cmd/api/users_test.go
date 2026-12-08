package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestNewToken(t *testing.T) {
	token, hash, err := newToken()
	if err != nil {
		t.Fatalf("newToken: %v", err)
	}

	if !strings.HasPrefix(token, "yk_") {
		t.Errorf("token %q missing yk_ prefix", token)
	}
	if len(token) != 3+64 { // "yk_" + 32 bytes hex
		t.Errorf("token length = %d, want %d", len(token), 3+64)
	}
	if hash != hashToken(token) {
		t.Errorf("returned hash does not match hashToken(token)")
	}
	if hash == token {
		t.Errorf("hash must not equal the token")
	}

	// Two mints must never collide — the token is the whole credential.
	token2, _, err := newToken()
	if err != nil {
		t.Fatalf("newToken second mint: %v", err)
	}
	if token2 == token {
		t.Errorf("two mints produced the same token")
	}
}

// Each test starts from a clean window: the real limiter is a package
// singleton and would otherwise leak hits between tests.
func resetLoginAttempts() {
	loginAttempt = &loginLimiter{hits: map[string]window{}}
}

// Login is the one handler whose whole decision path can be exercised without
// a DB, because the limiter and the body decode both sit ahead of the store.
func TestLoginRejectsBadJSON(t *testing.T) {
	resetLoginAttempts()
	srv := &yekeServer{}

	req := httptest.NewRequest(http.MethodPost, "/auth/login", strings.NewReader("{"))
	rr := httptest.NewRecorder()
	srv.handleLogin(rr, req)

	if rr.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", rr.Code, http.StatusBadRequest)
	}
}

// Ten bad attempts are free; the eleventh is stopped before the body is even
// read, so a client cannot use the endpoint as a password oracle past that.
func TestLoginRateLimitsByIP(t *testing.T) {
	resetLoginAttempts()
	srv := &yekeServer{}

	login := func(ip string) int {
		req := httptest.NewRequest(http.MethodPost, "/auth/login", strings.NewReader("{"))
		req.RemoteAddr = ip + ":41234"
		rr := httptest.NewRecorder()
		srv.handleLogin(rr, req)
		return rr.Code
	}

	for i := 1; i <= 10; i++ {
		if code := login("203.0.113.9"); code != http.StatusBadRequest {
			t.Fatalf("attempt %d: status = %d, want %d", i, code, http.StatusBadRequest)
		}
	}
	if code := login("203.0.113.9"); code != http.StatusTooManyRequests {
		t.Errorf("attempt 11: status = %d, want %d", code, http.StatusTooManyRequests)
	}
	if code := login("203.0.113.10"); code != http.StatusBadRequest {
		t.Errorf("other IP: status = %d, want %d", code, http.StatusBadRequest)
	}
}

// Every authenticated route must refuse to run unidentified rather than
// dereference a nil store for an anonymous caller.
func TestAuthRoutesRejectMissingToken(t *testing.T) {
	resetLoginAttempts()

	cases := []struct {
		name    string
		handler func(*yekeServer, http.ResponseWriter, *http.Request)
		method  string
		path    string
		body    string
	}{
		{"me", (*yekeServer).handleMe, http.MethodGet, "/me", ""},
		{"link", (*yekeServer).handleLink, http.MethodPost, "/me/link-account", `{"handle":"abc","password":"secret1"}`},
		{"logout", (*yekeServer).handleLogout, http.MethodPost, "/auth/logout", ""},
		{"personal data get", (*yekeServer).handlePersonalDataGet, http.MethodGet, "/me/personal-data", ""},
		{"personal data save", (*yekeServer).handlePersonalDataSave, http.MethodPost, "/me/personal-data", `{"full_name":"Aisha Rahman"}`},
		{"personal data delete", (*yekeServer).handlePersonalDataDelete, http.MethodDelete, "/me/personal-data", ""},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			srv := &yekeServer{}
			req := httptest.NewRequest(tc.method, tc.path, strings.NewReader(tc.body))
			rr := httptest.NewRecorder()

			tc.handler(srv, rr, req)

			if rr.Code != http.StatusUnauthorized {
				t.Fatalf("status = %d, want %d", rr.Code, http.StatusUnauthorized)
			}
		})
	}
}
