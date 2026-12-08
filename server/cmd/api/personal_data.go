package main

import (
	"encoding/json"
	"log"
	"net/http"

	"byakugan/internal/store"
)

// Personal data is PII (full name / NRIC / passport / phone / email). The ONLY
// way to read or write it is these own-scoped endpoints: the subject is always
// the bearer token's user id — there is no target-user parameter, so one user
// can never address another's row. No other endpoint selects these columns
// (see store.PersonalData), and they are never logged.
//
// PDPA posture: least-privilege access (own-only), explicit field lists, and a
// remove path (retention / erasure). Encryption at rest is the DB provider's
// disk encryption; column-level crypto is a follow-up if we tighten further.

type personalDataBody struct {
	FullName   *string `json:"full_name"`
	IC         *string `json:"ic"`
	PassportNo *string `json:"passport_no"`
	Phone      *string `json:"phone"`
	Email      *string `json:"email"`
}

func (s *yekeServer) handlePersonalDataGet(w http.ResponseWriter, r *http.Request) {
	uid := s.userID(r)
	if uid == "" {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	p, err := s.store.GetPersonalData(r.Context(), uid)
	if err != nil {
		log.Printf("[personal-data] GET failed: %v", err)
		http.Error(w, "could not read personal data", http.StatusServiceUnavailable)
		return
	}
	log.Printf(
		"[personal-data] GET ok: full_name=%t ic=%t passport_no=%t phone=%t email=%t",
		p.FullName != nil,
		p.IC != nil,
		p.PassportNo != nil,
		p.Phone != nil,
		p.Email != nil,
	)
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(personalDataBody{
		FullName: p.FullName, IC: p.IC, PassportNo: p.PassportNo, Phone: p.Phone, Email: p.Email,
	})
}

func (s *yekeServer) handlePersonalDataSave(w http.ResponseWriter, r *http.Request) {
	uid := s.userID(r)
	if uid == "" {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	var body personalDataBody
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		http.Error(w, "bad json", http.StatusBadRequest)
		return
	}
	// Empty string means "not provided" -> NULL, so the profile row's
	// "is anything saved" test stays honest.
	norm := func(v *string) *string {
		if v == nil || *v == "" {
			return nil
		}
		return v
	}
	p := store.PersonalData{
		FullName:   norm(body.FullName),
		IC:         norm(body.IC),
		PassportNo: norm(body.PassportNo),
		Phone:      norm(body.Phone),
		Email:      norm(body.Email),
	}
	if err := s.store.SetPersonalData(r.Context(), uid, p); err != nil {
		log.Printf("[personal-data] POST failed: %v", err)
		http.Error(w, "could not save personal data", http.StatusServiceUnavailable)
		return
	}
	log.Printf(
		"[personal-data] POST ok: full_name=%t ic=%t passport_no=%t phone=%t email=%t",
		p.FullName != nil,
		p.IC != nil,
		p.PassportNo != nil,
		p.Phone != nil,
		p.Email != nil,
	)
	w.WriteHeader(http.StatusNoContent)
}

func (s *yekeServer) handlePersonalDataDelete(w http.ResponseWriter, r *http.Request) {
	uid := s.userID(r)
	if uid == "" {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	if err := s.store.ClearPersonalData(r.Context(), uid); err != nil {
		http.Error(w, "could not remove personal data", http.StatusServiceUnavailable)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
