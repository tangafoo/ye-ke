package store

import (
	"context"
	"errors"
	"testing"
	"time"
)

// The map is yours first: a bbox read returns my pings plus the pings of people
// I'm friends with, and nothing else. This is a gate, not a UI filter — the
// server never sends what the client would hide.
func TestPingsInBBoxIsGatedToMeAndFriends(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	me := mkUser(t, st, true)
	friend := mkUser(t, st, true)
	stranger := mkUser(t, st, true)

	for _, u := range []string{me, friend, stranger} {
		mkPing(t, st, u, 3.1665, 101.6575, now)
	}

	// Which users' pings come back for `me` in this box.
	visible := func() map[string]bool {
		list, err := st.PingsInBBox(ctx, 3.16, 101.65, 3.17, 101.66,
			now.Add(-time.Minute), 50, me)
		if err != nil {
			t.Fatalf("PingsInBBox: %v", err)
		}
		got := map[string]bool{}
		for _, p := range list {
			got[p.UserID] = true
		}
		return got
	}

	// No friendship yet: my own ping only, even though three sit in the box.
	if got := visible(); len(got) != 1 || !got[me] {
		t.Errorf("visible = %v, want only me", got)
	}

	if _, err := st.pool.Exec(ctx,
		`INSERT INTO friends (acq_a, acq_b)
		 VALUES (LEAST($1::uuid, $2::uuid), GREATEST($1::uuid, $2::uuid))`,
		me, friend); err != nil {
		t.Fatalf("seed friendship: %v", err)
	}

	// Now the friend is visible; the stranger never is.
	if got := visible(); len(got) != 2 || !got[me] || !got[friend] {
		t.Errorf("visible = %v, want me + friend", got)
	}

	// The friend's own view is symmetric: them + me.
	friendView, err := st.PingsInBBox(ctx, 3.16, 101.65, 3.17, 101.66,
		now.Add(-time.Minute), 50, friend)
	if err != nil {
		t.Fatalf("PingsInBBox (friend): %v", err)
	}
	seen := map[string]bool{}
	for _, p := range friendView {
		seen[p.UserID] = true
	}
	if len(seen) != 2 || !seen[me] || !seen[friend] {
		t.Errorf("friend sees %v, want me + friend", seen)
	}

	// The stranger sees only themselves.
	strangerView, err := st.PingsInBBox(ctx, 3.16, 101.65, 3.17, 101.66,
		now.Add(-time.Minute), 50, stranger)
	if err != nil {
		t.Fatalf("PingsInBBox (stranger): %v", err)
	}
	if len(strangerView) != 1 || strangerView[0].UserID != stranger {
		t.Errorf("stranger sees %d pings, want only their own", len(strangerView))
	}
}

// An anonymous user is still a user: they see their own pins, and nobody else's
// — the gate does not depend on being registered.
func TestPingsInBBoxForAnonymousUser(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	anon := mkUser(t, st, false)
	registered := mkUser(t, st, true)

	mkPing(t, st, anon, 3.1665, 101.6575, now)
	mkPing(t, st, registered, 3.1666, 101.6576, now)

	list, err := st.PingsInBBox(ctx, 3.16, 101.65, 3.17, 101.66,
		now.Add(-time.Minute), 50, anon)
	if err != nil {
		t.Fatalf("PingsInBBox: %v", err)
	}
	if len(list) != 1 || list[0].UserID != anon {
		t.Fatalf("anon sees %d pings, want only their own", len(list))
	}
}

// Time and space filters still apply on top of the gate: a friend's old ping
// outside the window, or outside the bbox, is not returned.
func TestPingsInBBoxKeepsWindowAndBox(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	me := mkUser(t, st, true)
	friend := mkUser(t, st, true)

	if _, err := st.pool.Exec(ctx,
		`INSERT INTO friends (acq_a, acq_b)
		 VALUES (LEAST($1::uuid, $2::uuid), GREATEST($1::uuid, $2::uuid))`,
		me, friend); err != nil {
		t.Fatalf("seed friendship: %v", err)
	}

	mkPing(t, st, me, 3.1665, 101.6575, now)
	mkPing(t, st, friend, 3.1665, 101.6575, now.Add(-2*time.Hour)) // outside the window
	mkPing(t, st, friend, 3.2000, 101.7000, now)                   // outside the box

	list, err := st.PingsInBBox(ctx, 3.16, 101.65, 3.17, 101.66,
		now.Add(-time.Minute), 50, me)
	if err != nil {
		t.Fatalf("PingsInBBox: %v", err)
	}
	if len(list) != 1 || list[0].UserID != me {
		t.Errorf("got %d pings, want only mine (friend is old and far)", len(list))
	}
}

// The ping vocabulary is 'graff' and 'activity'. A stale client (or an old
// binary) sending 'roadblock' must be refused loudly, not stored as a kind the
// map can never render.
func TestAddPingKindVocabulary(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()

	for _, kind := range []string{"graff", "activity"} {
		u := mkUser(t, st, true)
		p, err := st.AddPing(ctx, u, kind, 3.1665, 101.6575, "", "")
		if err != nil {
			t.Fatalf("AddPing(%q): %v", kind, err)
		}
		if p.Kind != kind {
			t.Errorf("stored kind = %q, want %q", p.Kind, kind)
		}
	}

	u := mkUser(t, st, true)
	if _, err := st.AddPing(ctx, u, "roadblock", 3.1, 101.6, "", ""); !errors.Is(err, ErrPingKindInvalid) {
		t.Errorf("AddPing(roadblock) = %v, want ErrPingKindInvalid", err)
	}
}

// One ping every three minutes per user: the second write is refused rather
// than silently rate-limited by the map.
func TestAddPingCooldown(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()

	u := mkUser(t, st, true)
	if _, err := st.AddPing(ctx, u, "graff", 3.1665, 101.6575, "", ""); err != nil {
		t.Fatalf("first ping: %v", err)
	}
	if _, err := st.AddPing(ctx, u, "graff", 3.1666, 101.6576, "", ""); !errors.Is(err, ErrPingCooldown) {
		t.Errorf("second ping = %v, want ErrPingCooldown", err)
	}

	// A different user is unaffected.
	other := mkUser(t, st, true)
	if _, err := st.AddPing(ctx, other, "activity", 3.1665, 101.6575, "", ""); err != nil {
		t.Errorf("other user's first ping: %v", err)
	}
}
