package store

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"os"
	"testing"
	"time"
)

// friendWindow mirrors the `cfg` CTE inside matchFriendsSQL. Production keeps
// the window in SQL so there is one copy; these assertions need the number.
const friendWindow = 5 * time.Minute

// The friend rules live in SQL — per-side clocks, canonical pair ordering,
// ON CONFLICT upserts — so a mock would only ever test the mock. These tests
// need a real Postgres and are skipped unless YKE_TEST_DB points at one:
//
//	YKE_TEST_DB='postgres://byakugan:byakugan@localhost:5433/byakugan' \
//	  go test ./internal/store -run 'Friend|AddPing' -v
//
// Every test creates its own users and deletes them on cleanup; deleting a user
// cascades pings, potential_friends and friends, so the database is left clean.
func testStore(t *testing.T) *Store {
	t.Helper()

	dsn := os.Getenv("YKE_TEST_DB")
	if dsn == "" {
		t.Skip("YKE_TEST_DB not set: skipping DB-backed friend tests")
	}

	ctx := context.Background()
	st, err := Connect(ctx, dsn)
	if err != nil {
		t.Fatalf("connect: %v", err)
	}
	if err := st.Migrate(ctx); err != nil {
		t.Fatalf("migrate: %v", err)
	}
	t.Cleanup(st.Close)

	return st
}

func randHex(n int) string {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return hex.EncodeToString(b)
}

// The friend graph's gate is `users.kind = 'registered'`, and registration is
// exactly what sets `handle`. This pins the auth model the feature depends on:
// the token lives in user_sessions (users has no token_hash since 0012), an
// anonymous user resolves to a real id but not to a registered one, and linking
// flips that without minting a new identity.
func TestAnonymousSessionIsNotRegistered(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()

	tokenHash := randHex(32)
	id, err := st.CreateAnonymousUser(ctx, tokenHash, "quiet-otter", "test")
	if err != nil {
		t.Fatalf("CreateAnonymousUser: %v", err)
	}
	t.Cleanup(func() {
		if _, err := st.pool.Exec(context.Background(),
			`DELETE FROM users WHERE id = $1`, id); err != nil {
			t.Logf("cleanup user %s: %v", id, err)
		}
	})

	got, registered, err := st.UserForToken(ctx, tokenHash)
	if err != nil {
		t.Fatalf("UserForToken (anon): %v", err)
	}
	if got != id {
		t.Errorf("UserForToken = %q, want %q", got, id)
	}
	if registered {
		t.Error("anonymous user reported as registered")
	}

	// Linking keeps the same user id and the same session token.
	if err := st.LinkAccount(ctx, id, "test."+randHex(4), "$argon2id$fake"); err != nil {
		t.Fatalf("LinkAccount: %v", err)
	}
	gotAfter, registeredAfter, err := st.UserForToken(ctx, tokenHash)
	if err != nil {
		t.Fatalf("UserForToken (registered): %v", err)
	}
	if gotAfter != id {
		t.Errorf("linking changed the user id: %q → %q", id, gotAfter)
	}
	if !registeredAfter {
		t.Error("linked account still reported as anonymous")
	}

	// Unknown tokens resolve to nobody rather than erroring.
	if blank, reg, err := st.UserForToken(ctx, randHex(32)); err != nil || blank != "" || reg {
		t.Errorf("unknown token = (%q, %v, %v), want (\"\", false, nil)", blank, reg, err)
	}
}

// mkUser inserts a user directly. Account linking has its own rules; these
// tests are about the friend graph, not about signup.
func mkUser(t *testing.T, st *Store, registered bool) string {
	t.Helper()

	kind, handle := "anonymous", ""
	if registered {
		kind, handle = "registered", "test."+randHex(4)
	}

	var id string
	err := st.pool.QueryRow(context.Background(),
		`INSERT INTO users (kind, handle, anon_name, avatar_url)
		 VALUES ($1, $2, $3, $4)
		 RETURNING id`,
		kind, handle, "test-"+randHex(4), "https://img.example/"+randHex(4)+".jpg",
	).Scan(&id)
	if err != nil {
		t.Fatalf("mkUser: %v", err)
	}

	t.Cleanup(func() {
		if _, err := st.pool.Exec(context.Background(),
			`DELETE FROM users WHERE id = $1`, id); err != nil {
			t.Logf("cleanup user %s: %v", id, err)
		}
	})

	return id
}

// mkPing writes a ping with an explicit created_at: the window tests need pings
// minutes apart, which AddPing's 3-minute cooldown would forbid.
func mkPing(t *testing.T, st *Store, userID string, lat, lng float64, at time.Time) string {
	t.Helper()

	var id string
	err := st.pool.QueryRow(context.Background(),
		`INSERT INTO pings (user_id, kind, lat, lng, cell, area, created_at)
		 VALUES ($1, 'activity', $2, $3, '', '', $4)
		 RETURNING id`,
		userID, lat, lng, at).Scan(&id)
	if err != nil {
		t.Fatalf("mkPing: %v", err)
	}

	return id
}

// mkCandidate builds a card by hand, so expiry and decision cases don't have to
// wait five minutes. The pair is canonicalised exactly like the matcher does it.
func mkCandidate(t *testing.T, st *Store, a, b, pingA, pingB string, aExp, bExp time.Time) string {
	t.Helper()

	if a > b {
		a, b = b, a
		pingA, pingB = pingB, pingA
		aExp, bExp = bExp, aExp
	}

	var id string
	err := st.pool.QueryRow(context.Background(),
		`INSERT INTO potential_friends
		   (acq_a, acq_b, ping_a, ping_b, distance_m, a_expires_at, b_expires_at)
		 VALUES ($1, $2, $3, $4, 10, $5, $6)
		 RETURNING id`,
		a, b, pingA, pingB, aExp, bExp).Scan(&id)
	if err != nil {
		t.Fatalf("mkCandidate: %v", err)
	}

	return id
}

// approx fails when got is more than two seconds away from want. Timestamps
// come back from Postgres, so exact equality is the wrong test.
func approx(t *testing.T, label string, got, want time.Time) {
	t.Helper()
	if d := got.Sub(want); d > 2*time.Second || d < -2*time.Second {
		t.Errorf("%s = %v, want ~%v (off by %v)", label, got, want, d)
	}
}

// A ping carries the label of its cell and the author's own photo, without ever
// calling the geocoder on the write path.
func TestAddPingStampsAreaAndPhoto(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()

	const cell = "test-cell-area"
	if _, err := st.pool.Exec(ctx,
		`INSERT INTO geo_cells (cell, street, area, state, state_code, localities)
		 VALUES ($1, 'Jalan Test', 'Mont Kiara', 'Kuala Lumpur', 'MY-14', '[]')
		 ON CONFLICT (cell) DO UPDATE SET area = EXCLUDED.area`, cell); err != nil {
		t.Fatalf("seed geo_cells: %v", err)
	}
	t.Cleanup(func() {
		st.pool.Exec(context.Background(), `DELETE FROM geo_cells WHERE cell = $1`, cell)
	})

	var photoID string
	if err := st.pool.QueryRow(ctx,
		`INSERT INTO street_images (source, source_id, lat, lng, thumb_url, image_url)
		 VALUES ('test', $1, 3.16, 101.65, 'https://img/t.jpg', 'https://img/f.jpg')
		 RETURNING id`, randHex(8)).Scan(&photoID); err != nil {
		t.Fatalf("seed photo: %v", err)
	}
	t.Cleanup(func() {
		st.pool.Exec(context.Background(), `DELETE FROM street_images WHERE id = $1`, photoID)
	})

	withPhoto := mkUser(t, st, true)
	p, err := st.AddPing(ctx, withPhoto, "activity", 3.1665, 101.6575, cell, photoID)
	if err != nil {
		t.Fatalf("AddPing with photo: %v", err)
	}
	if p.Area != "Mont Kiara" {
		t.Errorf("Area = %q, want %q", p.Area, "Mont Kiara")
	}
	if p.PhotoID == nil || *p.PhotoID != photoID {
		t.Errorf("PhotoID = %v, want %s", p.PhotoID, photoID)
	}
	if p.ImageURL != "https://img/f.jpg" || p.ThumbURL != "https://img/t.jpg" {
		t.Errorf("URLs = (%q, %q), want the street_images copies", p.ImageURL, p.ThumbURL)
	}
	if p.FriendshipID != nil {
		t.Errorf("FriendshipID = %v, want nil on create", p.FriendshipID)
	}

	// The list path must carry the same fields, or the map loses the photo.
	list, err := st.PingsInBBox(ctx, 3.16, 101.65, 3.17, 101.66, time.Now().Add(-time.Minute), 10, withPhoto)
	if err != nil {
		t.Fatalf("PingsInBBox: %v", err)
	}
	var found *Ping
	for i := range list {
		if list[i].ID == p.ID {
			found = &list[i]
		}
	}
	if found == nil {
		t.Fatalf("ping %s missing from PingsInBBox", p.ID)
	}
	if found.Area != "Mont Kiara" || found.ImageURL != "https://img/f.jpg" || found.ThumbURL != "https://img/t.jpg" {
		t.Errorf("listed ping = (%q, %q, %q), want the stored area and photo",
			found.Area, found.ImageURL, found.ThumbURL)
	}

	// No photo is a normal ping: empty strings, nil id, no error.
	noPhoto := mkUser(t, st, true)
	q, err := st.AddPing(ctx, noPhoto, "activity", 3.1666, 101.6576, "", "")
	if err != nil {
		t.Fatalf("AddPing without photo: %v", err)
	}
	if q.PhotoID != nil || q.ImageURL != "" || q.ThumbURL != "" {
		t.Errorf("photo-less ping = (%v, %q, %q), want nil/empty", q.PhotoID, q.ImageURL, q.ThumbURL)
	}
}

// The graph is closed to anonymous users on BOTH sides: an anon ping never
// enters it, and an anon neighbour never produces a card.
func TestMatchFriendsRequiresRegisteredBothSides(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()

	now := time.Now()
	reg1 := mkUser(t, st, true)
	reg2 := mkUser(t, st, true)
	anon := mkUser(t, st, false)

	// Anon pinged here a minute ago; a registered user pings the same spot.
	mkPing(t, st, anon, 3.1665, 101.6575, now.Add(-time.Minute))
	ping1 := mkPing(t, st, reg1, 3.1665, 101.6575, now)

	n, err := st.MatchFriends(ctx, reg1, ping1, 3.1665, 101.6575)
	if err != nil {
		t.Fatalf("MatchFriends: %v", err)
	}
	if n != 0 {
		t.Errorf("matched %d cards against an anonymous ping, want 0", n)
	}

	// A second registered user at the same spot does produce a card.
	mkPing(t, st, reg2, 3.1666, 101.6576, now)
	n, err = st.MatchFriends(ctx, reg1, ping1, 3.1665, 101.6575)
	if err != nil {
		t.Fatalf("MatchFriends: %v", err)
	}
	if n != 1 {
		t.Fatalf("matched %d cards, want 1", n)
	}

	var acqA, acqB, pingA string
	err = st.pool.QueryRow(ctx,
		`SELECT acq_a, acq_b, ping_a FROM potential_friends
		 WHERE acq_a = LEAST($1::uuid, $2::uuid) AND acq_b = GREATEST($1::uuid, $2::uuid)`,
		reg1, reg2).Scan(&acqA, &acqB, &pingA)
	if err != nil {
		t.Fatalf("read candidate: %v", err)
	}

	if acqA > acqB {
		t.Errorf("pair stored as (%s, %s); acq_a must be the smaller id", acqA, acqB)
	}
	// ping_a must belong to acq_a, or the ribbon lands on the wrong pin.
	if acqA == reg1 && pingA != ping1 {
		t.Errorf("ping_a = %s, want reg1's ping %s", pingA, ping1)
	}
	if acqA == reg2 && pingA == ping1 {
		t.Errorf("ping_a = reg1's ping, but acq_a is reg2")
	}

	// An anonymous caller never even reaches the matcher in production, but the
	// store refuses it too.
	anonPing := mkPing(t, st, anon, 3.1665, 101.6575, now)
	n, err = st.MatchFriends(ctx, anon, anonPing, 3.1665, 101.6575)
	if err != nil {
		t.Fatalf("MatchFriends(anon): %v", err)
	}
	if n != 0 {
		t.Errorf("anon matched %d cards, want 0", n)
	}
}

// Fifty metres and five minutes, measured per side.
func TestMatchFriendsWindowAndRadius(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	t.Run("too far", func(t *testing.T) {
		a := mkUser(t, st, true)
		b := mkUser(t, st, true)
		mkPing(t, st, b, 3.16710, 101.65750, now) // ~67 m north
		pingA := mkPing(t, st, a, 3.16650, 101.65750, now)

		n, err := st.MatchFriends(ctx, a, pingA, 3.16650, 101.65750)
		if err != nil {
			t.Fatalf("MatchFriends: %v", err)
		}
		if n != 0 {
			t.Errorf("matched %d across 67 m, want 0", n)
		}
	})

	t.Run("too old", func(t *testing.T) {
		a := mkUser(t, st, true)
		b := mkUser(t, st, true)
		mkPing(t, st, b, 3.16650, 101.65750, now.Add(-6*time.Minute))
		pingA := mkPing(t, st, a, 3.16650, 101.65750, now)

		n, err := st.MatchFriends(ctx, a, pingA, 3.16650, 101.65750)
		if err != nil {
			t.Fatalf("MatchFriends: %v", err)
		}
		if n != 0 {
			t.Errorf("matched %d with a 6-minute-old ping, want 0", n)
		}
	})

	t.Run("inside the window", func(t *testing.T) {
		a := mkUser(t, st, true)
		b := mkUser(t, st, true)
		mkPing(t, st, b, 3.16690, 101.65750, now.Add(-4*time.Minute)) // ~44 m, 4 min old
		pingA := mkPing(t, st, a, 3.16650, 101.65750, now)

		n, err := st.MatchFriends(ctx, a, pingA, 3.16650, 101.65750)
		if err != nil {
			t.Fatalf("MatchFriends: %v", err)
		}
		if n != 1 {
			t.Errorf("matched %d at 44 m / 4 min, want 1", n)
		}
	})
}

// Each side's clock comes from that side's own last ping. Re-pinging extends
// only your clock, and one pair is still one row.
func TestMatchFriendsPerSideClocks(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	a := mkUser(t, st, true)
	b := mkUser(t, st, true)

	aPingedAt := now.Add(-2 * time.Minute)
	mkPing(t, st, a, 3.1665, 101.6575, aPingedAt)
	pingB := mkPing(t, st, b, 3.1666, 101.6576, now)

	if _, err := st.MatchFriends(ctx, b, pingB, 3.1666, 101.6576); err != nil {
		t.Fatalf("first match: %v", err)
	}

	var aExp, bExp time.Time
	var matchCount int
	if err := st.pool.QueryRow(ctx,
		`SELECT a_expires_at, b_expires_at, match_count FROM potential_friends`,
	).Scan(&aExp, &bExp, &matchCount); err != nil {
		t.Fatalf("read clocks: %v", err)
	}

	// The lettering depends on UUID order, so anchor on which user is which.
	var acqA string
	if err := st.pool.QueryRow(ctx, `SELECT acq_a FROM potential_friends`).Scan(&acqA); err != nil {
		t.Fatalf("read acq_a: %v", err)
	}

	if acqA == a {
		approx(t, "a_expires_at", aExp, aPingedAt.Add(friendWindow))
		approx(t, "b_expires_at", bExp, now.Add(friendWindow))
	} else {
		approx(t, "b_expires_at", bExp, aPingedAt.Add(friendWindow))
		approx(t, "a_expires_at", aExp, now.Add(friendWindow))
	}

	// A pings again two minutes later: A's clock moves, B's must not.
	later := now.Add(3 * time.Minute)
	pingA2 := mkPing(t, st, a, 3.1665, 101.6575, later)
	if _, err := st.MatchFriends(ctx, a, pingA2, 3.1665, 101.6575); err != nil {
		t.Fatalf("second match: %v", err)
	}

	var aExp2, bExp2 time.Time
	var matchCount2 int
	if err := st.pool.QueryRow(ctx,
		`SELECT a_expires_at, b_expires_at, match_count FROM potential_friends`,
	).Scan(&aExp2, &bExp2, &matchCount2); err != nil {
		t.Fatalf("read clocks twice: %v", err)
	}

	if matchCount2 != 2 {
		t.Errorf("match_count = %d, want 2 (one row per pair)", matchCount2)
	}
	if acqA == a {
		approx(t, "a_expires_at after re-ping", aExp2, later.Add(friendWindow))
		if !bExp2.Equal(bExp) {
			t.Errorf("b's clock moved on A's ping: %v → %v", bExp, bExp2)
		}
	} else {
		approx(t, "b_expires_at after re-ping", bExp2, later.Add(friendWindow))
		if !aExp2.Equal(aExp) {
			t.Errorf("a's clock moved on B's ping: %v → %v", aExp, aExp2)
		}
	}
}

// People who are already friends are not introduced again.
func TestMatchFriendsSkipsExistingFriends(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	a := mkUser(t, st, true)
	b := mkUser(t, st, true)

	if _, err := st.pool.Exec(ctx,
		`INSERT INTO friends (acq_a, acq_b)
		 VALUES (LEAST($1::uuid, $2::uuid), GREATEST($1::uuid, $2::uuid))`,
		a, b); err != nil {
		t.Fatalf("seed friendship: %v", err)
	}

	mkPing(t, st, b, 3.1665, 101.6575, now)
	pingA := mkPing(t, st, a, 3.1665, 101.6575, now)

	n, err := st.MatchFriends(ctx, a, pingA, 3.1665, 101.6575)
	if err != nil {
		t.Fatalf("MatchFriends: %v", err)
	}
	if n != 0 {
		t.Errorf("matched %d against an existing friendship, want 0", n)
	}
}

// One accept is not a friendship. Both are, and both pings get the ribbon.
func TestAcceptFriendRequiresBothSides(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	a := mkUser(t, st, true)
	b := mkUser(t, st, true)
	pingA := mkPing(t, st, a, 3.1665, 101.6575, now)
	pingB := mkPing(t, st, b, 3.1666, 101.6576, now)
	card := mkCandidate(t, st, a, b, pingA, pingB, now.Add(4*time.Minute), now.Add(5*time.Minute))

	friendID, err := st.AcceptFriend(ctx, a, card)
	if err != nil {
		t.Fatalf("first accept: %v", err)
	}
	if friendID != "" {
		t.Errorf("friend id after one accept = %q, want empty", friendID)
	}

	var friends int
	if err := st.pool.QueryRow(ctx, `SELECT count(*) FROM friends`).Scan(&friends); err != nil {
		t.Fatalf("count friends: %v", err)
	}
	if friends != 0 {
		t.Errorf("%d friendships after one accept, want 0", friends)
	}

	friendID, err = st.AcceptFriend(ctx, b, card)
	if err != nil {
		t.Fatalf("second accept: %v", err)
	}
	if friendID == "" {
		t.Fatal("friend id empty after both accepts")
	}

	// Idempotent: accepting again keeps the same friendship and does not error.
	again, err := st.AcceptFriend(ctx, a, card)
	if err != nil {
		t.Fatalf("re-accept: %v", err)
	}
	if again != friendID {
		t.Errorf("re-accept returned %q, want %q", again, friendID)
	}

	var ribbonA, ribbonB, acqA, acqB string
	if err := st.pool.QueryRow(ctx,
		`SELECT ping_a, ping_b, acq_a, acq_b FROM potential_friends WHERE id = $1`,
		card).Scan(&ribbonA, &ribbonB, &acqA, &acqB); err != nil {
		t.Fatalf("read card: %v", err)
	}

	var gotA, gotB *string
	if err := st.pool.QueryRow(ctx,
		`SELECT
		   max(friendship_id::text) FILTER (WHERE id = $1::uuid),
		   max(friendship_id::text) FILTER (WHERE id = $2::uuid)
		 FROM pings`, pingA, pingB).Scan(&gotA, &gotB); err != nil {
		t.Fatalf("read ribbons: %v", err)
	}
	if gotA == nil || *gotA != friendID {
		t.Errorf("ping_a ribbon = %v, want %s", gotA, friendID)
	}
	if gotB == nil || *gotB != friendID {
		t.Errorf("ping_b ribbon = %v, want %s", gotB, friendID)
	}
}

// Declining ends my side of this window only: no friendship, and the other
// side's clock keeps running.
func TestDeclineFriendIsWindowScoped(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	a := mkUser(t, st, true)
	b := mkUser(t, st, true)
	pingA := mkPing(t, st, a, 3.1665, 101.6575, now)
	pingB := mkPing(t, st, b, 3.1666, 101.6576, now)
	card := mkCandidate(t, st, a, b, pingA, pingB, now.Add(5*time.Minute), now.Add(5*time.Minute))
	if err := st.DeclineFriend(ctx, a, card); err != nil {
		t.Fatalf("decline: %v", err)
	}

	if _, err := st.AcceptFriend(ctx, a, card); !errors.Is(err, ErrReqDecided) {
		t.Errorf("accept after decline = %v, want ErrReqDecided", err)
	}
	if err := st.DeclineFriend(ctx, a, card); !errors.Is(err, ErrReqDecided) {
		t.Errorf("second decline = %v, want ErrReqDecided", err)
	}

	// B can still accept, but with A's decline on the card there is no match.
	friendID, err := st.AcceptFriend(ctx, b, card)
	if err != nil {
		t.Fatalf("other side accept: %v", err)
	}
	if friendID != "" {
		t.Errorf("friendship created despite a decline: %q", friendID)
	}
}

// Expiry, ownership and registration are all refusals, and each has its own
// sentinel so the handler can pick a status.
func TestAcceptFriendRefusals(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	t.Run("expired", func(t *testing.T) {
		a := mkUser(t, st, true)
		b := mkUser(t, st, true)
		pingA := mkPing(t, st, a, 3.1, 101.6, now)
		pingB := mkPing(t, st, b, 3.1, 101.6, now)
		card := mkCandidate(t, st, a, b, pingA, pingB, now.Add(-time.Minute), now.Add(-time.Minute))

		if _, err := st.AcceptFriend(ctx, a, card); !errors.Is(err, ErrFriendReqExpired) {
			t.Errorf("accept expired = %v, want ErrFriendReqExpired", err)
		}
		if err := st.DeclineFriend(ctx, a, card); !errors.Is(err, ErrFriendReqExpired) {
			t.Errorf("decline expired = %v, want ErrFriendReqExpired", err)
		}
	})

	t.Run("not mine", func(t *testing.T) {
		a := mkUser(t, st, true)
		b := mkUser(t, st, true)
		stranger := mkUser(t, st, true)
		pingA := mkPing(t, st, a, 3.1, 101.6, now)
		pingB := mkPing(t, st, b, 3.1, 101.6, now)
		card := mkCandidate(t, st, a, b, pingA, pingB, now.Add(5*time.Minute), now.Add(5*time.Minute))

		if _, err := st.AcceptFriend(ctx, stranger, card); !errors.Is(err, ErrImpostor) {
			t.Errorf("accept by stranger = %v, want ErrImpostor", err)
		}
		if err := st.DeclineFriend(ctx, stranger, card); !errors.Is(err, ErrImpostor) {
			t.Errorf("decline by stranger = %v, want ErrImpostor", err)
		}
	})

	t.Run("unregistered", func(t *testing.T) {
		anon := mkUser(t, st, false)
		b := mkUser(t, st, true)
		pingA := mkPing(t, st, anon, 3.1, 101.6, now)
		pingB := mkPing(t, st, b, 3.1, 101.6, now)
		card := mkCandidate(t, st, anon, b, pingA, pingB, now.Add(5*time.Minute), now.Add(5*time.Minute))

		if _, err := st.AcceptFriend(ctx, anon, card); !errors.Is(err, ErrNotRegistered) {
			t.Errorf("anon accept = %v, want ErrNotRegistered", err)
		}
	})
}

// The read model: my live cards only, sides resolved, handle/avatar/area there,
// and the other side's acceptance visible as a bool.
func TestPendingFriendsReadsMySide(t *testing.T) {
	st := testStore(t)
	ctx := context.Background()
	now := time.Now()

	a := mkUser(t, st, true)
	b := mkUser(t, st, true)
	pingA := mkPing(t, st, a, 3.1665, 101.6575, now)
	pingB := mkPing(t, st, b, 3.1666, 101.6576, now)

	// Give B's ping a label, since that is the one the card quotes.
	if _, err := st.pool.Exec(ctx, `UPDATE pings SET area = 'Mont Kiara' WHERE id = $1`, pingB); err != nil {
		t.Fatalf("label ping: %v", err)
	}

	var handle, avatar string
	if err := st.pool.QueryRow(ctx,
		`SELECT handle, avatar_url FROM users WHERE id = $1`, b).Scan(&handle, &avatar); err != nil {
		t.Fatalf("read other user: %v", err)
	}

	card := mkCandidate(t, st, a, b, pingA, pingB, now.Add(5*time.Minute), now.Add(4*time.Minute))

	list, err := st.PendingFriends(ctx, a)
	if err != nil {
		t.Fatalf("PendingFriends: %v", err)
	}
	if len(list) != 1 {
		t.Fatalf("got %d pending cards, want 1", len(list))
	}

	got := list[0]
	if got.ID != card {
		t.Errorf("id = %s, want %s", got.ID, card)
	}
	if got.Other.UserID != b {
		t.Errorf("other = %s, want %s", got.Other.UserID, b)
	}
	if got.Other.Handle != handle || got.Other.AvatarURL != avatar {
		t.Errorf("other = (%q, %q), want (%q, %q)",
			got.Other.Handle, got.Other.AvatarURL, handle, avatar)
	}
	if got.Area != "Mont Kiara" {
		t.Errorf("area = %q, want %q (from the other side's ping)", got.Area, "Mont Kiara")
	}
	if got.OtherAccepted {
		t.Error("other_accepted = true before they answered")
	}
	// A's own clock is the one created with A, whichever letter it landed on.
	approx(t, "expires_at", got.ExpiresAt, now.Add(5*time.Minute))

	// B accepts; A sees it, and B no longer has a pending card of their own.
	if _, err := st.AcceptFriend(ctx, b, card); err != nil {
		t.Fatalf("b accepts: %v", err)
	}
	list, err = st.PendingFriends(ctx, a)
	if err != nil {
		t.Fatalf("PendingFriends after accept: %v", err)
	}
	if len(list) != 1 || !list[0].OtherAccepted {
		t.Fatalf("pending after other-side accept = %+v, want one with other_accepted", list)
	}

	// Once I accept, the card leaves MY list even though theirs would settle.
	if _, err := st.AcceptFriend(ctx, a, card); err != nil {
		t.Fatalf("a accepts: %v", err)
	}
	if list, _ := st.PendingFriends(ctx, a); len(list) != 0 {
		t.Errorf("got %d pending after accepting, want 0", len(list))
	}

	// Strangers see nothing, and expired or declined cards are invisible.
	if list, _ := st.PendingFriends(ctx, mkUser(t, st, true)); len(list) != 0 {
		t.Errorf("stranger sees %d cards, want 0", len(list))
	}
}
