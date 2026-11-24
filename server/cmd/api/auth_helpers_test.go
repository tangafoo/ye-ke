package main

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"byakugan/internal/store"
)

var errBoom = errors.New("boom")

func TestValidateHandle(t *testing.T) {
	cases := []struct {
		name   string
		handle string
		want   bool
	}{
		{"simple", "razor", true},
		{"min length", "abc", true},
		{"max length", "abcdefghijklmnopqrst", true},
		{"underscore and dash", "a_b-c", true},
		{"digits", "123", true},
		{"one dot", "street.writer", true},
		{"digits then letters", "9lives", true},
		{"too short", "ab", false},
		{"too long", "abcdefghijklmnopqrstu", false},
		{"uppercase must be lowered first", "Razor", false},
		{"leading dot", ".razor", false},
		{"trailing dot", "razor.", false},
		{"two dots", "street.writer.kid", false},
		{"leading dash", "-razor", false},
		{"leading underscore", "_razor", false},
		{"space", "street writer", false},
		{"at sign", "@razor", false},
		{"emoji", "razor🔥", false},
		{"empty", "", false},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := validateHandle(tc.handle); got != tc.want {
				t.Errorf("validateHandle(%q) = %v, want %v", tc.handle, got, tc.want)
			}
		})
	}
}

func TestBearer(t *testing.T) {
	cases := []struct {
		name   string
		header string
		want   string
	}{
		{"well formed", "Bearer yk_abc", "yk_abc"},
		{"empty token", "Bearer ", ""},
		{"missing header", "", ""},
		{"lowercase scheme", "bearer yk_abc", ""},
		{"no space", "Beareryk_abc", ""},
		{"basic scheme", "Basic yk_abc", ""},
		{"raw token", "yk_abc", ""},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodGet, "/me", nil)
			if tc.header != "" {
				req.Header.Set("Authorization", tc.header)
			}
			if got := bearer(req); got != tc.want {
				t.Errorf("bearer(%q) = %q, want %q", tc.header, got, tc.want)
			}
		})
	}
}

func TestDeviceOf(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/me", nil)
	if got := deviceOf(req); got != "unknown" {
		t.Errorf("deviceOf(no header) = %q, want %q", got, "unknown")
	}

	req.Header.Set("X-Device", "ios")
	if got := deviceOf(req); got != "ios" {
		t.Errorf("deviceOf(ios) = %q, want %q", got, "ios")
	}
}

func TestClientIP(t *testing.T) {
	cases := []struct {
		name       string
		remoteAddr string
		want       string
	}{
		{"ipv4 with port", "203.0.113.9:50123", "203.0.113.9"},
		{"ipv6 with port", "[2001:db8::1]:50123", "2001:db8::1"},
		{"no port", "203.0.113.9", "203.0.113.9"},
		{"empty", "", ""},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodGet, "/me", nil)
			req.RemoteAddr = tc.remoteAddr
			if got := clientIP(req); got != tc.want {
				t.Errorf("clientIP(%q) = %q, want %q", tc.remoteAddr, got, tc.want)
			}
		})
	}
}

func TestLoginLimiterAllowsTenPerWindow(t *testing.T) {
	l := &loginLimiter{hits: map[string]window{}}

	for i := 1; i <= 10; i++ {
		if !l.allow("203.0.113.9") {
			t.Fatalf("attempt %d was blocked, want allowed", i)
		}
	}
	if l.allow("203.0.113.9") {
		t.Error("attempt 11 was allowed, want blocked")
	}

	// One noisy client must not lock out everyone behind the same NAT-less IP.
	if !l.allow("203.0.113.10") {
		t.Error("a different IP was blocked by another IP's window")
	}
}

// The window is 5 minutes from its first hit. Seeding the clock avoids a
// five-minute sleep.
func TestLoginLimiterResetsAfterWindow(t *testing.T) {
	l := &loginLimiter{hits: map[string]window{}}

	l.hits["203.0.113.9"] = window{start: time.Now(), count: 10}
	if l.allow("203.0.113.9") {
		t.Fatal("full window was allowed to continue")
	}

	l.hits["203.0.113.9"] = window{start: time.Now().Add(-6 * time.Minute), count: 10}
	if !l.allow("203.0.113.9") {
		t.Error("expired window was not reset")
	}
	if got := l.hits["203.0.113.9"].count; got != 1 {
		t.Errorf("count after reset = %d, want 1", got)
	}
}

func TestAccountErrors(t *testing.T) {
	cases := []struct {
		name string
		err  error
		want int // 0 means "no response written"
	}{
		{"no error writes nothing", nil, 0},
		{"handle taken is a conflict", store.ErrHandleTaken, http.StatusConflict},
		{"no effect is a conflict", store.ErrNoEffect, http.StatusConflict},
		{"anything else is a server problem", errBoom, http.StatusServiceUnavailable},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rr := httptest.NewRecorder()
			reported := accountErrors(rr, tc.err)

			if tc.err == nil {
				if reported {
					t.Error("nil error reported as handled")
				}
				return
			}
			if !reported {
				t.Error("error not reported as handled")
			}
			if rr.Code != tc.want {
				t.Errorf("status = %d, want %d", rr.Code, tc.want)
			}
		})
	}
}
