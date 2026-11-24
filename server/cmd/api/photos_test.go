package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// An idempotency key goes verbatim into a public R2 URL and into the
// namespaced source_id ("<user>:<key>"), so it must never need escaping and
// must never contain the ':' that separates the two halves.
func TestIdempotencyKey(t *testing.T) {
	cases := []struct {
		name string
		key  string
		want bool
	}{
		{"dart uuid", "550e8400-e29b-41d4-a716-446655440000", true},
		{"uppercase uuid", "550E8400-E29B-41D4-A716-446655440000", true},
		{"only word chars", "___---abc", true},
		{"exactly 8", "12345678", true},
		{"exactly 64", strings.Repeat("a", 64), true},
		{"7 is too short", "1234567", false},
		{"65 is too long", strings.Repeat("a", 65), false},
		{"empty", "", false},
		{"slash forks the r2 path", "abc/defgh", false},
		{"colon forges the namespace", "abc:defgh", false},
		{"dot dot", "../../etc", false},
		{"space", "abc defgh", false},
		{"trailing newline", "abcdefgh\n", false},
		{"unicode", "abcdefgé", false},
		{"query char", "abcdefgh?", false},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := idemKeyRE.MatchString(tc.key); got != tc.want {
				t.Errorf("MatchString(%q) = %v, want %v", tc.key, got, tc.want)
			}
		})
	}
}

// Upload is behind an account: no bearer token must stop before the blob and
// the store are ever touched (both are nil here on purpose).
func TestPhotoUploadRequiresSession(t *testing.T) {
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
			req := httptest.NewRequest(http.MethodPost, "/photos", nil)
			if tc.header != "" {
				req.Header.Set("Authorization", tc.header)
			}
			rr := httptest.NewRecorder()

			srv.handlePhotoUpload(rr, req)

			if rr.Code != http.StatusUnauthorized {
				t.Fatalf("status = %d, want %d", rr.Code, http.StatusUnauthorized)
			}
		})
	}
}

// The receipt is the client's only handle on the upload; the field names are
// the contract, so a rename has to break a test rather than the app.
func TestPhotoReceiptJSON(t *testing.T) {
	var buf strings.Builder
	if err := json.NewEncoder(&buf).Encode(photoReceipt{
		ID: "abc", Lat: 3.1, Lng: 101.6, ThumbURL: "t", ImageURL: "i",
	}); err != nil {
		t.Fatal(err)
	}

	var got map[string]any
	if err := json.Unmarshal([]byte(buf.String()), &got); err != nil {
		t.Fatal(err)
	}

	for _, key := range []string{"id", "lat", "lng", "thumb_url", "image_url"} {
		if _, ok := got[key]; !ok {
			t.Errorf("receipt is missing %q: %s", key, buf.String())
		}
	}
	if len(got) != 5 {
		t.Errorf("receipt has %d fields, want 5: %s", len(got), buf.String())
	}
}
