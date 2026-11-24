package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"byakugan/internal/store"
)

// Upload is behind an account: no bearer token must stop before the blob and
// the store are ever touched (both are nil here on purpose).
func TestAvatarUploadRequiresSession(t *testing.T) {
	cases := []struct {
		name   string
		header string
	}{
		{"no header", ""},
		{"empty bearer", "Bearer "},
		{"wrong scheme", "Token yk_abc"},
		{"no space", "Beareryk_abc"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			srv := &byakuganServer{}
			req := httptest.NewRequest(http.MethodPost, "/me/avatar", nil)
			if tc.header != "" {
				req.Header.Set("Authorization", tc.header)
			}
			rr := httptest.NewRecorder()

			srv.handleAvatarUpload(rr, req)

			if rr.Code != http.StatusUnauthorized {
				t.Fatalf("status = %d, want %d", rr.Code, http.StatusUnauthorized)
			}
		})
	}
}

// Delete is behind an account too: no bearer token must stop before the store
// is touched (nil here on purpose).
func TestAvatarDeleteRequiresSession(t *testing.T) {
	cases := []struct {
		name   string
		header string
	}{
		{"no header", ""},
		{"empty bearer", "Bearer "},
		{"wrong scheme", "Token yk_abc"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			srv := &byakuganServer{}
			req := httptest.NewRequest(http.MethodDelete, "/me/avatar", nil)
			if tc.header != "" {
				req.Header.Set("Authorization", tc.header)
			}
			rr := httptest.NewRecorder()

			srv.handleAvatarDelete(rr, req)

			if rr.Code != http.StatusUnauthorized {
				t.Fatalf("status = %d, want %d", rr.Code, http.StatusUnauthorized)
			}
		})
	}
}

// Avatars live under their own prefix. Sharing "photo/<uid>/" would let one
// idempotency key name both a street photo and a face.
func TestAvatarObjectKey(t *testing.T) {
	got := avatarObjectKey("u1", "550e8400-e29b-41d4-a716-446655440000")
	want := "avatar/u1/550e8400-e29b-41d4-a716-446655440000_256.jpg"

	if got != want {
		t.Fatalf("avatarObjectKey = %q, want %q", got, want)
	}
	if strings.Contains(got, "photo/") {
		t.Errorf("avatar key must not sit in the photo namespace: %q", got)
	}
	if strings.Count(got, "_256") != 1 {
		t.Errorf("avatar key should carry exactly one size suffix: %q", got)
	}
}

// The client's only handle on the new picture; a rename has to break a test,
// not the profile screen.
func TestAvatarReceiptJSON(t *testing.T) {
	var buf strings.Builder
	if err := json.NewEncoder(&buf).Encode(avatarReceipt{AvatarURL: "https://img.example/a.jpg"}); err != nil {
		t.Fatal(err)
	}

	var got map[string]any
	if err := json.Unmarshal([]byte(buf.String()), &got); err != nil {
		t.Fatal(err)
	}
	if _, ok := got["avatar_url"]; !ok {
		t.Errorf("receipt is missing avatar_url: %s", buf.String())
	}
	if len(got) != 1 {
		t.Errorf("receipt has %d fields, want 1: %s", len(got), buf.String())
	}
}

// /me must always carry the key — the app reads it with no "does it exist"
// branch. An account that never uploaded gets "", not a missing field.
func TestProfileJSONCarriesAvatarURL(t *testing.T) {
	var buf strings.Builder
	if err := json.NewEncoder(&buf).Encode(store.Profile{ID: "u1"}); err != nil {
		t.Fatal(err)
	}

	var got map[string]any
	if err := json.Unmarshal([]byte(buf.String()), &got); err != nil {
		t.Fatal(err)
	}
	if v, ok := got["avatar_url"]; !ok {
		t.Errorf("profile is missing avatar_url: %s", buf.String())
	} else if v != "" {
		t.Errorf("unset avatar_url = %v, want empty string", v)
	}
}
