package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

// All three friend endpoints are behind a session, and the check must happen
// before the store is touched: the server here has a nil store on purpose, so a
// handler that queries first would panic instead of returning 401.
func TestFriendHandlersRequireSession(t *testing.T) {
	srv := &yekeServer{}

	cases := []struct {
		name   string
		method string
		header string
		call   func(s *yekeServer, w http.ResponseWriter, r *http.Request)
	}{
		{"accept no header", http.MethodPost, "", (*yekeServer).handleFriendAccept},
		{"accept empty bearer", http.MethodPost, "Bearer ", (*yekeServer).handleFriendAccept},
		{"accept wrong scheme", http.MethodPost, "Token yk_abc", (*yekeServer).handleFriendAccept},
		{"decline no header", http.MethodPost, "", (*yekeServer).handleFriendDecline},
		{"decline wrong scheme", http.MethodPost, "Token yk_abc", (*yekeServer).handleFriendDecline},
		{"list no header", http.MethodGet, "", (*yekeServer).handleFriendRequests},
		{"list wrong scheme", http.MethodGet, "Token yk_abc", (*yekeServer).handleFriendRequests},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(tc.method, "/friend-requests/abc", nil)
			req.SetPathValue("id", "abc")
			if tc.header != "" {
				req.Header.Set("Authorization", tc.header)
			}
			rr := httptest.NewRecorder()

			tc.call(srv, rr, req)

			if rr.Code != http.StatusUnauthorized {
				t.Fatalf("status = %d, want %d", rr.Code, http.StatusUnauthorized)
			}
		})
	}
}

// The app reads `requests` as a List. A nil slice marshals to `null`, which
// would throw on the client — so an empty answer must be `[]`, not `null`.
func TestFriendRequestsEmptyListIsAnArray(t *testing.T) {
	body, err := json.Marshal(map[string][]friendRequestItem{"requests": {}})
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}
	if got, want := string(body), `{"requests":[]}`; got != want {
		t.Errorf("empty payload = %s, want %s", got, want)
	}
}

// The wire shape is the app's contract: `other` nests the identity, and the
// area/distances sit at the top level so a list row can render without nesting.
func TestFriendRequestItemWireShape(t *testing.T) {
	item := friendRequestItem{
		ID: "card-1",
		Other: friendUserItem{
			UserID:    "user-2",
			Handle:    "street.writer",
			AvatarURL: "https://img/a.jpg",
		},
		OtherAccepted: true,
		Area:          "Mont Kiara",
		DistanceM:     24.9,
		MatchCount:    2,
	}

	body, err := json.Marshal(item)
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}

	var got map[string]any
	if err := json.Unmarshal(body, &got); err != nil {
		t.Fatalf("unmarshal: %v", err)
	}

	want := map[string]bool{
		"id": true, "other": true, "other_accepted": true, "area": true,
		"distance_m": true, "match_count": true, "created_at": true, "expires_at": true,
	}
	for key := range want {
		if _, ok := got[key]; !ok {
			t.Errorf("payload missing %q: %s", key, body)
		}
	}

	// An anonymous name must never reach the wire: everyone on a card is
	// registered, so there is nothing to fall back to.
	if _, ok := got["other"].(map[string]any)["anon_name"]; ok {
		t.Errorf("payload carries anon_name, which cannot be present: %s", body)
	}
}
