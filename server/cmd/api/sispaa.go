package main

import (
	"byakugan/internal/blob"
	"byakugan/internal/scan"
	"byakugan/internal/sispaa"
	"byakugan/internal/store"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"strings"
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

// Suria KLCC — the fallback filing point when the device is outside Malaysia
// (or has no usable fix), so a grievance always routes to a real MY agency.
const suriaKLCC = "3.1578,101.7117"

// inMalaysia reuses scan's Malaysia bbox — one source of truth for the border,
// shared with the scanner rather than duplicated in the client.
func inMalaysia(lat, lng *float64) bool {
	if lat == nil || lng == nil {
		return false
	}
	r, ok := scan.RegionFor(*lat, *lng)
	return ok && r.Code == "MY"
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
	// A grievance is a real government submission: require a linked account
	// (handle + password), not just an anonymous id. The FE gates too; this is
	// the enforcement that can't be bypassed by calling the API directly.
	prof, err := s.store.Profile(r.Context(), uid)
	if err != nil || prof.Handle == "" {
		http.Error(w, "link an account (handle + password) to submit a grievance", http.StatusUnauthorized)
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

	// Outside Malaysia (or no fix) we file from Suria KLCC. Adjust before Begin
	// so the session — and therefore cpLatLng/cpLocation and the ledger row —
	// all carry the same clamped point.
	if lat, lng := sispaa.ParseLatLng(sub.LatLng); !inMalaysia(lat, lng) {
		sub.LatLng = suriaKLCC
		sub.Location = "Suria KLCC, Kuala Lumpur"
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
		http.Error(w, "no ticket marker in response; check SPAB for your ID Tiket", http.StatusBadGateway)
	default:
		http.Error(w, err.Error(), http.StatusBadGateway)
	}
}

// handleGrievancePhoto stores one grievance photo in R2 under the
// `grievances/<userId>/` prefix (separate from street photos so the founder can
// look back per user). Mirrors handlePhotoUpload: idempotent, resized, but no
// lat/lng and no street_images row — these are evidence, not ledger pins.
func (s *yekeServer) handleGrievancePhoto(w http.ResponseWriter, r *http.Request) {
	me, ok := s.userHasSession(w, r)
	if !ok {
		return
	}
	if s.blob == nil {
		http.Error(w, "photo storage not configured", http.StatusServiceUnavailable)
		return
	}

	key := strings.TrimSpace(r.Header.Get("X-Idempotency-Key"))
	if !idemKeyRE.MatchString(key) {
		http.Error(w, "missing or invalid X-Key", http.StatusBadRequest)
		return
	}
	sessionID := strings.TrimSpace(r.Header.Get("X-Grievance-Session"))

	r.Body = http.MaxBytesReader(w, r.Body, maxPhotoBytes)
	if err := r.ParseMultipartForm(4 << 20); err != nil {
		http.Error(w, "photo too large or malformed", http.StatusRequestEntityTooLarge)
		return
	}
	defer r.MultipartForm.RemoveAll()

	f, _, err := r.FormFile("photo")
	if err != nil {
		http.Error(w, "missing photo file", http.StatusBadRequest)
		return
	}
	defer f.Close()

	src, err := io.ReadAll(io.LimitReader(f, maxPhotoBytes))
	if err != nil {
		http.Error(w, "could not read photo", http.StatusBadRequest)
		return
	}
	switch http.DetectContentType(src) {
	case "image/jpeg", "image/png", "image/webp":
	default:
		http.Error(w, "only JPEG, PNG, or WebP photos please", http.StatusUnsupportedMediaType)
		return
	}

	full, err := blob.Resize(src, fullWidth, 82)
	if err != nil {
		http.Error(w, "that file isn't a readable image", http.StatusUnsupportedMediaType)
		return
	}
	thumb, err := blob.Resize(src, thumbWidth, 80)
	if err != nil {
		http.Error(w, "that file isn't a readable image", http.StatusUnsupportedMediaType)
		return
	}

	prefix := "grievances/" + me + "/" + key
	fullURL, err := s.blob.Put(r.Context(), prefix+"_1024.jpg", "image/jpeg", full)
	if err != nil {
		http.Error(w, "could not store photo [F]", http.StatusServiceUnavailable)
		return
	}
	thumbURL, err := s.blob.Put(r.Context(), prefix+"_256.jpg", "image/jpeg", thumb)
	if err != nil {
		http.Error(w, "could not store photo [T]", http.StatusServiceUnavailable)
		return
	}

	if err := s.store.InsertGrievancePhoto(r.Context(), me, sessionID, fullURL, thumbURL); err != nil {
		log.Printf("[grievance] photo stored but ledger write failed: %v", err)
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusCreated)
	json.NewEncoder(w).Encode(map[string]string{
		"image_url": fullURL,
		"thumb_url": thumbURL,
	})
}
