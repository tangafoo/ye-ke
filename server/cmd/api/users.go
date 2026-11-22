package main

import (
	"byakugan/internal/namegen"

	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"strings"
)

type authResponse struct {
	UserID   string `json:"user_id"`
	Token    string `json:"token"`
	Handle   string `json:"handle"`
	AnonName string `json:"anon_name"`
}

type credentialRequest struct {
	Handle   string `json:"handle"`
	Password string `json:"password"`
}

// Identity is anonymous-first: the app calls POST /users/anonymous once on
// first launch and gets back an id + bearer token — no signup, no email.
// The token is shown exactly once; the DB keeps only its sha256, so a dump
// of the users table impersonates nobody. OAuth linking (user_identities)
// rides on top of this later without changing the user id.

// newToken mints a fresh bearer token and its storable hash. 32 random bytes
// is comfortably beyond guessable; the yk_ prefix makes leaked tokens
// greppable in logs and configs.
func newToken() (token, hash string, err error) {
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return "", "", fmt.Errorf("token entropy: %w", err)
	}
	token = "yk_" + hex.EncodeToString(raw)
	return token, hashToken(token), nil
}

func hashToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

func (s *byakuganServer) handleAnonymousUser(w http.ResponseWriter, r *http.Request) {
	token, hash, err := newToken()
	if err != nil {
		log.Printf("[users] token generation failed: %v", err)
		http.Error(w, "token creation failed", http.StatusServiceUnavailable)
		return
	}

	device := r.Header.Get("X-Device")
	if device == "" {
		device = "unknown"
	}
	name := namegen.TwoWords()

	id, err := s.store.CreateAnonymousUser(r.Context(), hash, name, device)
	if err != nil {
		log.Printf("[users] create failed: %v", err)
		http.Error(w, "failure in [create user] step", http.StatusServiceUnavailable)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(authResponse{UserID: id, Token: token, AnonName: name})
}

func (s *byakuganServer) handleMe(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.userIsRegistered(w, r)
	if !ok {
		http.Error(w, "no user found - are you sure you're logged on?", http.StatusServiceUnavailable)
		return
	}

	profile, err := s.store.Profile(r.Context(), userID)
	if err != nil {
		http.Error(w, "couldn't load your profile. please try again later", http.StatusServiceUnavailable)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(profile)
}

func (s *byakuganServer) handleLink(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.userIsRegistered(w, r)
	if !ok {
		http.Error(w, "no user found - are you sure you're logged on?", http.StatusServiceUnavailable)
		return
	}

	var req credentialRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "bad request", http.StatusBadRequest)
		return
	}

	handle := strings.ToLower(strings.TrimSpace(req.Handle))
	if !handleRE.MatchString(handle) {
		http.Error(w, "handle must be 3-20 characters. Letters, numbers, or special characters ('.', '_', '-')", http.StatusBadRequest)
		return
	}
	if len(req.Password) < 6 || len(req.Password) > 101 {
		http.Error(w, "Password must be between length 8 to 101. Might be too long or short atm.", http.StatusBadRequest)
		return
	}

	hash, err := hashPassword(req.Password)
	if err != nil {
		log.Printf("[password hashing] something went wrong: %v", err)
		http.Error(w, "YeKe pass-hashing has failed.", http.StatusServiceUnavailable)
		return
	}
	// we dont give a password, we give a hash
	if accountErrors(w, s.store.LinkAccount(r.Context(), userID, handle, hash)) {
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]any{"message": "success", "user_id": userID, "handle": handle})
}

func (s *byakuganServer) handleLogin(w http.ResponseWriter, r *http.Request) {
	if !loginAttempt.allow(clientIP(r)) {
		http.Error(w, "too many login requests - hackerbot shutting the gates", http.StatusTooManyRequests)
		return
	}

	var req credentialRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "bad request", http.StatusBadRequest)
		return
	}

	handle := strings.ToLower(strings.TrimSpace(req.Handle))
	id, storedPassHash, err := s.store.Credentials(r.Context(), handle)
	if err != nil {
		http.Error(w, "lookup via handle failed", http.StatusServiceUnavailable)
		return
	}
	if id == "" || !verifyPassword(req.Password, storedPassHash) {
		http.Error(w, "wrong handle or password", http.StatusUnauthorized)
		return
	}

	token, hash, err := newToken()
	if err != nil {
		log.Printf("[users] token generation failed: %v", err)
		http.Error(w, "token creation failed", http.StatusServiceUnavailable)
		return
	}
	if err := s.store.CreateSession(r.Context(), id, hash, r.Header.Get("X-Device")); err != nil {
		http.Error(w, "could not create a user session", http.StatusServiceUnavailable)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(authResponse{UserID: id, Token: token, Handle: handle})
}

func (s *byakuganServer) handleLogout(w http.ResponseWriter, r *http.Request) {
	token := bearer(r)
	if token == "" {
		http.Error(w, "no account to logout - sign in first", http.StatusUnauthorized)
		return
	}

	if err := s.store.RevokeSession(r.Context(), hashToken(token)); err != nil {
		http.Error(w, "could not log you out right now", http.StatusServiceUnavailable)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

// userID resolves the request's optional bearer token to a user id.
// Anonymous-first means every failure mode — no header, unknown token, DB
// hiccup — returns "" and the request proceeds unidentified.
func (s *byakuganServer) userID(r *http.Request) string {
	token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	if !ok || token == "" {
		return ""
	}

	id, err := s.store.UserForToken(r.Context(), hashToken(token))
	if err != nil {
		log.Printf("[users] token resolve failed (continuing anonymous): %v", err)
		return ""
	}
	return id
}
