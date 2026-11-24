package main

import (
	"encoding/json"
	"io"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"

	"byakugan/internal/blob"
	"byakugan/internal/store"
)

const (
	maxPhotoBytes = 12 << 20
	fullWidth     = 1024
	thumbWidth    = 256
)

// To make sure the key doesnt have any '/' characters - even tho we are the ones supplying the idemKey in FE (hackproofing)
var idemKeyRE = regexp.MustCompile(`^[A-Za-z0-9_-]{8,64}$`)

type photoReceipt struct {
	ID       string  `json:"id"`
	Lat      float64 `json:"lat"`
	Lng      float64 `json:"lng"`
	ThumbURL string  `json:"thumb_url"`
	ImageURL string  `json:"image_url"`
}

func (s *byakuganServer) handlePhotoUpload(w http.ResponseWriter, r *http.Request) {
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

	r.Body = http.MaxBytesReader(w, r.Body, maxPhotoBytes)
	if err := r.ParseMultipartForm(4 << 20); err != nil {
		http.Error(w, "photo too large or malformed", http.StatusRequestEntityTooLarge)
		return
	}
	defer r.MultipartForm.RemoveAll()

	lat, errLat := strconv.ParseFloat(r.FormValue("lat"), 64)
	lng, errLng := strconv.ParseFloat(r.FormValue("lng"), 64)
	if errLat != nil || errLng != nil ||
		lat < -90 || lat > 90 || lng < -180 || lng > 180 {
		http.Error(w, "lat/lng missing or out of range", http.StatusBadRequest)
		return
	}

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

	// preliminary checker - only detecting the shape of 'src' / the image. REAL unsupported check comes in 'full' and 'thumb'
	switch http.DetectContentType(src) {
	case "image/jpeg", "image/png", "image/webp":
	default:
		http.Error(w, "only JPEG, PNG, or WebP photos please", http.StatusUnsupportedMediaType)
		return
	}

	full, err := blob.Resize(src, fullWidth, 82)
	if err != nil {
		http.Error(w, "that file isn't a readable image",
			http.StatusUnsupportedMediaType)
		return
	}

	thumb, err := blob.Resize(src, thumbWidth, 80)
	if err != nil {
		http.Error(w, "that file isn't a readable image",
			http.StatusUnsupportedMediaType)
		return
	}

	prefix := "photo/" + me + "/" + key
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

	var takenAt *time.Time
	if t, err := time.Parse(time.RFC3339, r.FormValue("taken_at")); err == nil {
		takenAt = &t
	}

	sourceID := me + ":" + key
	// upload to our own internal DB now, where the R2 bucket image lives
	saved, err := s.store.InsertUserPhoto(r.Context(), store.StreetImage{
		SourceID: sourceID,
		Lat:      lat, Lng: lng,
		ThumbURL: thumbURL, ImageURL: fullURL,
		CapturedAt: takenAt, CreatorUserID: me,
	})
	if err != nil {
		http.Error(w, "could not save photo", http.StatusServiceUnavailable)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusCreated)
	json.NewEncoder(w).Encode(photoReceipt{
		ID:       saved.ID,
		Lat:      saved.Lat,
		Lng:      saved.Lng,
		ThumbURL: saved.ThumbURL,
		ImageURL: saved.ImageURL,
	})
}
