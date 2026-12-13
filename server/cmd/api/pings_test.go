package main

import (
	"encoding/json"
	"testing"
	"time"

	"byakugan/internal/store"
)

// A ping is the map's only data source, so every column we now store has to
// survive the store → wire hop: area for the label, both photo URLs for the
// thumbnail, and friendship_id for the "friendship made here" marker.
func TestPingItemCarriesAreaPhotoAndRibbon(t *testing.T) {
	photo := "photo-1"
	ribbon := "friend-1"
	created := time.Date(2026, 12, 12, 9, 30, 0, 0, time.UTC)

	p := store.Ping{
		ID:           "ping-1",
		UserID:       "user-1",
		Kind:         "activity",
		Lat:          3.1665,
		Lng:          101.6575,
		Cell:         "w2839xb",
		Area:         "Mont Kiara",
		PhotoID:      &photo,
		ImageURL:     "https://img/full.jpg",
		ThumbURL:     "https://img/thumb.jpg",
		FriendshipID: &ribbon,
		CreatedAt:    created,
	}

	item := toPingItem(p, "user-1")

	if item.Area != "Mont Kiara" {
		t.Errorf("Area = %q, want %q", item.Area, "Mont Kiara")
	}
	if item.ImageURL != "https://img/full.jpg" || item.ThumbURL != "https://img/thumb.jpg" {
		t.Errorf("photo URLs = (%q, %q), want both carried", item.ImageURL, item.ThumbURL)
	}
	if item.FriendshipID == nil || *item.FriendshipID != "friend-1" {
		t.Errorf("FriendshipID = %v, want %q", item.FriendshipID, "friend-1")
	}
	if !item.Mine {
		t.Error("Mine = false for the owner")
	}
	if !item.CreatedAt.Equal(created) {
		t.Errorf("CreatedAt = %v, want %v", item.CreatedAt, created)
	}

	// Someone else's ping: same fields, Mine false. The cell stays server-side.
	other := toPingItem(p, "user-2")
	if other.Mine {
		t.Error("Mine = true for a stranger")
	}
	if other.Area != "Mont Kiara" {
		t.Errorf("stranger loses the area: %q", other.Area)
	}

	body, err := json.Marshal(item)
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}
	var got map[string]any
	if err := json.Unmarshal(body, &got); err != nil {
		t.Fatalf("unmarshal: %v", err)
	}
	for _, key := range []string{
		"id", "kind", "lat", "lng", "area", "image_url", "thumb_url",
		"friendship_id", "created_at", "mine",
	} {
		if _, ok := got[key]; !ok {
			t.Errorf("ping payload missing %q: %s", key, body)
		}
	}
	if _, ok := got["cell"]; ok {
		t.Errorf("ping payload leaks the geohash cell: %s", body)
	}
}

// A ping with no photo and no ribbon must serialise as empty, not as a wrong
// zero that the app could mistake for real content.
func TestPingItemWithoutPhotoOrRibbon(t *testing.T) {
	item := toPingItem(store.Ping{
		ID: "ping-2", UserID: "user-1", Kind: "roadblock",
		Lat: 3.1, Lng: 101.6, CreatedAt: time.Now(),
	}, "user-1")

	if item.ImageURL != "" || item.ThumbURL != "" {
		t.Errorf("URLs = (%q, %q), want empty", item.ImageURL, item.ThumbURL)
	}
	if item.FriendshipID != nil {
		t.Errorf("FriendshipID = %v, want nil", item.FriendshipID)
	}
}
