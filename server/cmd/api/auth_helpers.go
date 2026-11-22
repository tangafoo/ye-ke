package main

import (
	"errors"
	"net"
	"net/http"
	"regexp"
	"strings"
	"sync"
	"time"

	"byakugan/internal/store"
)

var userHandleRE = regexp.MustCompile(`^[a-z0-9][a-z0-9_-]*(\.[a-z0-9_-]+)?$`)

func validateHandle(s string) bool {
	return len(s) >= 3 && len(s) <= 20 && userHandleRE.MatchString(s)
}

func deviceOf(r *http.Request) string {
	if d := r.Header.Get("X-Device"); d != "" {
		return d
	}
	return "unknown"
}

func bearer(r *http.Request) string {
	t, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	if !ok {
		return ""
	}
	return t
}

func (s *byakuganServer) userHasSession(w http.ResponseWriter, r *http.Request) (string, bool) {
	id := s.userID(r)
	if id == "" {
		http.Error(w, "no user found - are you sure you're logged on?", http.StatusUnauthorized)
		return "", false
	}
	return id, true
}

type window struct {
	start time.Time
	count int
}

type loginLimiter struct {
	mu   sync.Mutex
	hits map[string]window
}

func (l *loginLimiter) allow(ip string) bool {
	now := time.Now()

	l.mu.Lock()
	defer l.mu.Unlock()

	w := l.hits[ip]
	// its been 5 minutes, reset the start timer
	if now.Sub(w.start) > 5*time.Minute {
		w = window{start: now}
	}

	// if req more than 10 times (e.g. some dude trying to login 10 times)
	if w.count >= 10 {
		return false
	}

	w.count++
	l.hits[ip] = w

	return true
}

var loginAttempt = &loginLimiter{hits: map[string]window{}}

func clientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

func accountErrors(w http.ResponseWriter, err error) bool {
	switch {
	case err == nil:
		return false
	case errors.Is(err, store.ErrHandleTaken):
		http.Error(w, err.Error(), http.StatusConflict)
	case errors.Is(err, store.ErrNoEffect):
		http.Error(w, err.Error(), http.StatusConflict)
	default:
		http.Error(w, "could not create account right now", http.StatusServiceUnavailable)
	}
	return true
}
