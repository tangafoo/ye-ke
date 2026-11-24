package main

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"

	"byakugan/internal/blob"
)

// An avatar is much smaller than a street photo (it renders at ~96 px), so one
// 256 px square-capable JPEG is the whole asset — no 1024 copy to pay for.
const avatarWidth = 256

type avatarReceipt struct {
	AvatarURL string `json:"avatar_url"`
}

// avatarObjectKey keeps avatars out of the "photo/" namespace entirely, so a
// user id + idempotency key can never address a street photo (or the reverse).
func avatarObjectKey(userID, key string) string {
	return "avatar/" + userID + "/" + key + "_256.jpg"
}

// handleAvatarUpload stores a profile picture. It is deliberately NOT
// POST /photos: that path needs lat/lng and writes a street_images row, which
// would drop the user's face onto the public map. Here the only record is
// users.avatar_url.
func (s *byakuganServer) handleAvatarUpload(w http.ResponseWriter, r *http.Request) {
	me, ok := s.userHasSession(w, r)
	if !ok {
		return
	}

	// Same key rules as photo upload: it becomes part of a public object key,
	// so no '/', no ':', 8-64 chars of [A-Za-z0-9_-].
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

	thumb, err := blob.Resize(src, avatarWidth, 85)
	if err != nil {
		http.Error(w, "that file isn't a readable image",
			http.StatusUnsupportedMediaType)
		return
	}

	// A distinct key per upload: objects are cached immutable for a year, so
	// reusing the key would pin the old face in every browser. A retry with
	// the same idempotency key overwrites the same bytes — that's the point.
	objectKey := avatarObjectKey(me, key)
	url, err := s.blob.Put(r.Context(), objectKey, "image/jpeg", thumb)
	if err != nil {
		http.Error(w, "could not store avatar [A]", http.StatusServiceUnavailable)
		return
	}

	if err := s.store.SetAvatar(r.Context(), me, url); err != nil {
		http.Error(w, "could not save avatar", http.StatusServiceUnavailable)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusCreated)
	json.NewEncoder(w).Encode(avatarReceipt{AvatarURL: url})
}

// handleAvatarDelete removes the profile picture. The object bytes stay in R2
// (immutable, cached, and tiny) — clearing users.avatar_url is what makes the
// app show its placeholder again. Idempotent: deleting a missing avatar is a
// success, same as any other DELETE.
func (s *byakuganServer) handleAvatarDelete(w http.ResponseWriter, r *http.Request) {
	me, ok := s.userHasSession(w, r)
	if !ok {
		return
	}

	if err := s.store.ClearAvatar(r.Context(), me); err != nil {
		http.Error(w, "could not delete avatar", http.StatusServiceUnavailable)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}
