package main

import (
	"byakugan/internal/sispaa"
	"byakugan/internal/store"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"sync"
	"time"
)

type sispaaEntry struct {
	uid string
	s   *sispaa.Session
	exp time.Time
}

type sispaaGate struct {
	mu       sync.Mutex
	live     map[string]*sispaaEntry
	otp      map[string]int
	outdated map[string]bool
}

const sispaaDailyCap = 5

func sispaaBase() string {
	if b := os.Getenv("SISPAA_BASE"); b != "" {
		return b
	}
	return "https://pcb.spab.gov.my/eApps"
}

func (g *sispaaGate) sweepExpiredSessions(now time.Time) {
	for id, e := range g.live {
		if now.After(e.exp) {
			delete(g.live, id)
		}
	}
}

func newSessionID() (string, error) {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", fmt.Errorf("[sispaa] making session id: %w", err)
	}
	return hex.EncodeToString(b[:]), nil
}

func (s *yekeServer) handleGrievanceBegin(w http.ResponseWriter, r *http.Request) {
	uid := s.userID(r)
	if uid == "" {
		http.Error(w, "cannot submit action form if not registered", http.StatusUnauthorized)
		return
	}
	now := time.Now()
	day := uid + "|" + now.Format("02-01-2006")

	s.sispaaGate.mu.Lock()

	s.sispaaGate.sweepExpiredSessions(now)

	capped := s.sispaaGate.otp[day] >= sispaaDailyCap
	down := s.sispaaGate.outdated[sispaaBase()]

	s.sispaaGate.mu.Unlock()

	if capped {
		http.Error(w, "Cannot send OTP. You've hit your daily cap", http.StatusTooManyRequests)
		return
	}

	if down {
		http.Error(w, "The main man is down. Yeke cannot send messages to GS", http.StatusServiceUnavailable)
		return
	}

	count, err := s.store.CountGrievancesToday(r.Context(), uid)
	if err != nil {
		http.Error(w, "Couldn't fetch submission counts for today.", http.StatusServiceUnavailable)
		return
	}
	if count >= sispaaDailyCap {
		http.Error(w, "Daily submission cap reached.", http.StatusTooManyRequests)
		return
	}

	var sub sispaa.Submission
	if err := json.NewDecoder(r.Body).Decode(&sub); err != nil {
		http.Error(w, "bad json", http.StatusBadRequest)
		return
	}

	sess, err := s.sispaa.Begin(r.Context(), sub)
	if err != nil {
		s.sispaaFail(w, err)
		return
	}
	id, err := newSessionID()
	if err != nil {
		http.Error(w, "[sispaa] failed creating session ID for action form submit.", http.StatusInternalServerError)
		return
	}

	s.sispaaGate.mu.Lock()

	s.sispaaGate.live[id] = &sispaaEntry{
		uid: uid,
		s:   sess,
		exp: now.Add(6 * time.Minute),
	}
	s.sispaaGate.otp[day]++

	s.sispaaGate.mu.Unlock()

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"session_id": id})
}

func (s *yekeServer) handleGrievanceFinish(w http.ResponseWriter, r *http.Request) {
	uid := s.userID(r)
	if uid == "" {
		http.Error(w, "link an account first", http.StatusUnauthorized)
		return
	}

	var req struct {
		SessionID, Code string
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "bad json", http.StatusBadRequest)
		return
	}

	now := time.Now()
	s.sispaaGate.mu.Lock()
	s.sispaaGate.sweepExpiredSessions(now)

	e, ok := s.sispaaGate.live[req.SessionID]
	if ok {
		delete(s.sispaaGate.live, req.SessionID)
	}
	s.sispaaGate.mu.Unlock()

	if !ok || now.After(e.exp) {
		http.Error(w, "session expired", http.StatusGone)
		return
	}
	if e.uid != uid {
		http.Error(w, "session belongs to another account", http.StatusForbidden)
		return
	}

	tk, err := s.sispaa.Finish(r.Context(), e.s, req.Code)
	if err != nil {
		s.sispaaFail(w, err)
		return
	}

	sub := e.s.Submission()
	lat, lng := sispaa.ParseLatLng(sub.LatLng)
	if err := s.store.LogGrievance(r.Context(), store.Grievance{
		UserID:    uid,
		TicketID:  tk.ID,
		Host:      sispaaBase(),
		Subject:   sub.Subject,
		Municipal: sub.Municipal,
		Location:  sub.Location,
		Lat:       lat,
		Lng:       lng,
	}); err != nil {
		log.Printf("[sispaa] ticket %s issued but ledger write failed: %v", tk.ID, err)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"ticket_id": tk.ID})
}

func (s *yekeServer) sispaaFail(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, sispaa.ErrOTP):
		http.Error(w, err.Error(), http.StatusBadRequest)
	case errors.Is(err, sispaa.ErrValidation):
		http.Error(w, err.Error(), http.StatusUnprocessableEntity)
	case errors.Is(err, sispaa.ErrCapped):
		http.Error(w, err.Error(), http.StatusTooManyRequests)
	case
		errors.Is(err, sispaa.ErrHostCaptcha),
		errors.Is(err, sispaa.ErrShape):
		s.sispaaGate.mu.Lock()
		s.sispaaGate.outdated[sispaaBase()] = true
		s.sispaaGate.mu.Unlock()

		http.Error(w, err.Error(), http.StatusServiceUnavailable)
	case errors.Is(err, sispaa.ErrNoTicket):
		log.Print(err.Error())
	default:
		http.Error(w, err.Error(), http.StatusBadGateway)
	}
}
