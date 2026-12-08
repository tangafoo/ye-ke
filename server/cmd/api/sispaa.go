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
	"sync/atomic"
	"time"
)

type sispaaEntry struct {
	uid string
	s   *sispaa.Session
	exp time.Time
}

// grievanceStats counts each stage of the real submission pipeline. Process
// local: reset on restart, so treat the metrics endpoint as a live gauge.
type grievanceStats struct {
	begin             atomic.Int64
	finish            atomic.Int64
	ticketParsed      atomic.Int64
	ticketParseFailed atomic.Int64
	ledgerSaved       atomic.Int64
	ledgerFailed      atomic.Int64
}

type sispaaGate struct {
	mu       sync.Mutex
	live     map[string]*sispaaEntry
	otp      map[string]int
	outdated map[string]bool

	// Double-tap guard: one begin per user in flight, plus a short cooldown
	// after a successful OTP request.
	inFlight  map[string]bool
	lastBegin map[string]time.Time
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
	// The begin cooldown only matters for seconds; drop stale entries so the
	// map doesn't grow with every user who ever filed.
	for uid, t := range g.lastBegin {
		if now.Sub(t) > time.Hour {
			delete(g.lastBegin, uid)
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
	s.grievanceStats.begin.Add(1)
	log.Printf("[grievance] stage=begin user=%s", uid)

	s.sispaaGate.mu.Lock()

	s.sispaaGate.sweepExpiredSessions(now)

	capped := s.sispaaGate.otp[day] >= sispaaDailyCap
	down := s.sispaaGate.outdated[sispaaBase()]
	throttled := s.sispaaGate.inFlight[uid] ||
		now.Sub(s.sispaaGate.lastBegin[uid]) < 20*time.Second
	if !capped && !down && !throttled {
		s.sispaaGate.inFlight[uid] = true
	}

	s.sispaaGate.mu.Unlock()

	if capped {
		http.Error(w, "Cannot send OTP. You've hit your daily cap", http.StatusTooManyRequests)
		return
	}

	if down {
		http.Error(w, "The main man is down. Yeke cannot send messages to GS", http.StatusServiceUnavailable)
		return
	}

	if throttled {
		http.Error(w, "OTP already requested. Wait a moment, then try again.", http.StatusTooManyRequests)
		return
	}

	// Clear the in-flight guard on every failure path; it is set to begun only
	// once the OTP request succeeds.
	begun := false
	defer func() {
		if begun {
			return
		}
		s.sispaaGate.mu.Lock()
		delete(s.sispaaGate.inFlight, uid)
		s.sispaaGate.mu.Unlock()
	}()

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

	otpStarted := time.Now()
	log.Printf(
		"[grievance] begin: requesting OTP (mobile_present=%t email_present=%t)",
		strings.TrimSpace(sub.Mobile) != "",
		strings.TrimSpace(sub.Email) != "",
	)
	sess, err := s.sispaa.Begin(r.Context(), sub)
	if err != nil {
		log.Printf(
			"[grievance] stage=otp_request_failed class=%s elapsed_ms=%d",
			sispaaErrorClass(err),
			time.Since(otpStarted).Milliseconds(),
		)
		s.sispaaFail(w, err)
		return
	}
	log.Printf(
		"[grievance] stage=otp_requested elapsed_ms=%d",
		time.Since(otpStarted).Milliseconds(),
	)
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
	delete(s.sispaaGate.inFlight, uid)
	s.sispaaGate.lastBegin[uid] = now

	s.sispaaGate.mu.Unlock()
	begun = true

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

	s.grievanceStats.finish.Add(1)
	log.Printf("[grievance] stage=finish user=%s", uid)

	now := time.Now()
	s.sispaaGate.mu.Lock()
	s.sispaaGate.sweepExpiredSessions(now)

	e, ok := s.sispaaGate.live[req.SessionID]
	s.sispaaGate.mu.Unlock()

	if !ok || now.After(e.exp) {
		http.Error(w, "session expired", http.StatusGone)
		return
	}
	if e.uid != uid {
		http.Error(w, "session belongs to another account", http.StatusForbidden)
		return
	}

	finishStarted := time.Now()
	tk, err := s.sispaa.Finish(r.Context(), e.s, req.Code)
	if err != nil {
		if errors.Is(err, sispaa.ErrNoTicket) || errors.Is(err, sispaa.ErrValidation) {
			s.grievanceStats.ticketParseFailed.Add(1)
		}
		// Keep the session on a wrong/expired OTP so the user can retry
		// without requesting a new OTP and burning the daily cap.
		log.Printf(
			"[grievance] stage=finish_failed class=%s elapsed_ms=%d",
			sispaaErrorClass(err),
			time.Since(finishStarted).Milliseconds(),
		)
		s.sispaaFail(w, err)
		return
	}

	// Only a verified, submitted ticket consumes the session.
	s.sispaaGate.mu.Lock()
	delete(s.sispaaGate.live, req.SessionID)
	s.sispaaGate.mu.Unlock()

	s.grievanceStats.ticketParsed.Add(1)
	log.Printf(
		"[grievance] stage=finish_ok ticket=%s elapsed_ms=%d",
		tk.ID,
		time.Since(finishStarted).Milliseconds(),
	)

	sub := e.s.Submission()
	lat, lng := sispaa.ParseLatLng(sub.LatLng)
	if err := s.store.LogGrievance(r.Context(), store.Grievance{
		UserID:    uid,
		TicketID:  tk.ID,
		Host:      sispaaBase(),
		Subject:   sub.Subject,
		Detail:    sub.Detail,
		CpTyp:     sub.Type,
		Target:    sub.TargetID,
		Municipal: sub.Municipal,
		Location:  sub.Location,
		Lat:       lat,
		Lng:       lng,
	}); err != nil {
		s.grievanceStats.ledgerFailed.Add(1)
		log.Printf("[grievance] stage=ledger_failed ticket=%s user=%s err=%v", tk.ID, uid, err)
	} else {
		s.grievanceStats.ledgerSaved.Add(1)
		log.Printf("[grievance] stage=ledger_saved ticket=%s user=%s", tk.ID, uid)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"ticket_id": tk.ID})
}

func sispaaErrorClass(err error) string {
	switch {
	case errors.Is(err, sispaa.ErrOTP):
		return "otp_rejected"
	case errors.Is(err, sispaa.ErrValidation):
		return "form_validation"
	case errors.Is(err, sispaa.ErrCapped):
		return "daily_cap"
	case errors.Is(err, sispaa.ErrHostCaptcha):
		return "captcha"
	case errors.Is(err, sispaa.ErrShape):
		return "site_shape"
	case errors.Is(err, sispaa.ErrNoTicket):
		return "no_ticket"
	default:
		return "upstream"
	}
}

func (s *yekeServer) handleGrievanceMetrics(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]int64{
		"begin":               s.grievanceStats.begin.Load(),
		"finish":              s.grievanceStats.finish.Load(),
		"otp_verified":        sispaa.OTPVerifiedCount(),
		"ticket_parsed":       s.grievanceStats.ticketParsed.Load(),
		"ticket_parse_failed": s.grievanceStats.ticketParseFailed.Load(),
		"ledger_saved":        s.grievanceStats.ledgerSaved.Load(),
		"ledger_failed":       s.grievanceStats.ledgerFailed.Load(),
	})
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
