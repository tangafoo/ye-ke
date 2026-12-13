package store

import (
	"context"
	"errors"
	"fmt"
	"math"
	"time"

	"github.com/jackc/pgx/v5"
)

const FriendRadiusM = 50.0

var (
	ErrNoNewFriendFound = errors.New("no friend connections found")
	ErrImpostor         = errors.New("no matching ID found")
	ErrFriendReqExpired = errors.New("friend request expired")
	ErrReqDecided       = errors.New("friend request already accepted / declined")
	ErrNotRegistered    = errors.New("anonymous users cannot add friends")
)

type FriendStatus string

const (
	FriendPending       FriendStatus = "pending"
	FriendOtherAccepted FriendStatus = "other_accepted"
	FriendWaiting       FriendStatus = "waiting"
	FriendExpired       FriendStatus = "expired"
)

type FriendDetails struct {
	UserID    string
	Handle    string
	AvatarURL string
}

type FriendRequest struct {
	ID            string
	Other         FriendDetails
	OtherAccepted bool
	Area          string
	Status        string
	DistanceM     float64
	MatchCount    int
	CreatedAt     time.Time
	ExpiresAt     time.Time
}

type FriendCardItem struct {
	FriendRequest
	Status FriendStatus
}

func friendStatus(mine, theirs *time.Time, expires, now time.Time) FriendStatus {
	switch {
	case now.After(expires):
		return FriendExpired
	case mine != nil:
		return FriendWaiting
	case theirs != nil:
		return FriendOtherAccepted
	default:
		return FriendPending
	}
}

func (s *Store) MatchFriends(ctx context.Context, me, pingID string, lat, lng float64) (int, error) {
	dLat := FriendRadiusM / 111_320.0
	dLng := FriendRadiusM / (111_320.0 * math.Cos(lat*math.Pi/180))

	tag, err := s.pool.Exec(
		ctx, matchFriendsSQL, me,
		pingID, lat-dLat, lat+dLat,
		lng-dLng, lng+dLng, lat, lng,
	)
	if err != nil {
		return 0, fmt.Errorf("[friend] match: %w", err)
	}
	return int(tag.RowsAffected()), nil
}

const matchFriendsSQL = `
	WITH config AS (
		SELECT interval '5 minutes' AS window
	),
	mine AS (
		SELECT p.created_at + c.window AS expires_at
		FROM pings p, config c
		WHERE p.id = $2::uuid
			AND EXISTS (
				SELECT 1 FROM users u
				WHERE u.id = $1::uuid AND u.kind = 'registered'
			)
	),
	neighbours AS (
		SELECT DISTINCT ON (p.user_id)
			p.id, p.user_id, p.created_at, p.lat, p.lng
		FROM pings p, config c
		WHERE p.user_id <> $1::uuid
			AND p.lat BETWEEN $3 AND $4
			AND p.lng BETWEEN $5 AND $6
			AND p.created_at > now() - c.window
			AND EXISTS (
				SELECT 1 FROM users u
				WHERE u.id = p.user_id AND u.kind = 'registered'
			)
			AND NOT EXISTS (
				SELECT 1 FROM friends f
				WHERE f.acq_a = LEAST($1::uuid, p.user_id)
					AND f.acq_b = GREATEST($1::uuid, p.user_id)
			)
			ORDER BY p.user_id, p.created_at DESC
	)
	INSERT INTO potential_friends (
		acq_a, acq_b, ping_a, ping_b, distance_m, a_expires_at, b_expires_at
	)
	SELECT
		LEAST($1::uuid, n.user_id),
		GREATEST($1::uuid, n.user_id),
		CASE WHEN $1::uuid < n.user_id THEN $2::uuid ELSE n.id END,
		CASE WHEN $1::uuid < n.user_id THEN n.id ELSE $2::uuid END,
		sqrt(pow((n.lat - $7) * 111320.0, 2)
			+ pow((n.lng - $8) * 111320.0 * cos(radians($7)), 2)),
		CASE WHEN $1::uuid < n.user_id THEN m.expires_at
			ELSE n.created_at + c.window END,
		CASE WHEN $1::uuid < n.user_id THEN 
			n.created_at + c.window ELSE m.expires_at END
	FROM neighbours n, mine m, config c
	ON CONFLICT (acq_a, acq_b) DO UPDATE SET
		match_count		= potential_friends.match_count + 1,
		last_matched_at	= now(),
		a_expires_at	= CASE WHEN potential_friends.acq_a = $1::uuid
								THEN GREATEST(potential_friends.a_expires_at, (SELECT expires_at FROM mine))
								ELSE potential_friends.a_expires_at END,
		b_expires_at	= CASE WHEN potential_friends.acq_b = $1::uuid
								THEN GREATEST(potential_friends.b_expires_at, (SELECT expires_at FROM mine))
								ELSE potential_friends.b_expires_at END,
		a_accepted_at	= CASE WHEN potential_friends.a_expires_at < now()
								AND potential_friends.b_expires_at < now()
								THEN NULL ELSE potential_friends.a_accepted_at END,
		b_accepted_at	= CASE WHEN potential_friends.a_expires_at < now()
								AND potential_friends.b_expires_at < now()
								THEN NULL ELSE potential_friends.b_accepted_at END,
		a_declined_at	= CASE WHEN potential_friends.a_expires_at < now()
								AND potential_friends.b_expires_at < now()
								THEN NULL ELSE potential_friends.a_declined_at END,
		b_declined_at	= CASE WHEN potential_friends.a_expires_at < now()
								AND potential_friends.b_expires_at < now()
								THEN NULL ELSE potential_friends.b_declined_at END,
		a_dismissed_at	= CASE WHEN potential_friends.a_expires_at < now()
								AND potential_friends.b_expires_at < now()
								THEN NULL ELSE potential_friends.a_dismissed_at END,
		b_dismissed_at	= CASE WHEN potential_friends.a_expires_at < now()
								AND potential_friends.b_expires_at < now()
								THEN NULL ELSE potential_friends.b_dismissed_at END;
`

const getPotentialFriendsSQL = `
	SELECT acq_a, acq_b, ping_a, ping_b, 
	a_expires_at, b_expires_at, a_accepted_at, b_accepted_at, 
	a_declined_at, b_declined_at,
		EXISTS (
			SELECT 1 FROM users u
			WHERE u.id = $2::uuid AND u.kind = 'registered'
		) AS me_registered
	FROM potential_friends
	WHERE id = $1
	FOR UPDATE;
`

const acceptFriend_ASQL = `
	UPDATE potential_friends SET a_accepted_at = now() WHERE id = $1;
`

const acceptFriend_BSQL = `
	UPDATE potential_friends SET b_accepted_at = now() WHERE id = $1;
`

const declineFriend_ASQL = `
	UPDATE potential_friends 
	SET a_declined_at = now(), a_dismissed_at = COALESCE(a_dismissed_at, now()) 
	WHERE id = $1;
`

const declineFriend_BSQL = `
	UPDATE potential_friends 
	SET b_declined_at = now(), b_dismissed_at = COALESCE(b_dismissed_at, now()) 
	WHERE id = $1;
`

const upsertFriendSQL = `
	INSERT INTO friends (acq_a, acq_b) VALUES ($1, $2)
	ON CONFLICT (acq_a, acq_b) DO UPDATE SET created_at = friends.created_at
	RETURNING id;
`

const retireCardSQL = `
	UPDATE potential_friends
	SET a_dismissed_at = COALESCE(a_dismissed_at, now()),
		b_dismissed_at = COALESCE(b_dismissed_at, now())
	WHERE id = $1;
`

const makeFriendPingSQL = `
	UPDATE pings SET friendship_id = $1 WHERE id IN ($2::uuid, $3::uuid);
`

func (s *Store) AcceptFriend(ctx context.Context, me, id string) (string, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return "", fmt.Errorf("[friend] begin: %w", err)
	}
	defer tx.Rollback(ctx)

	var acqA, acqB, pingA, pingB string
	var aExp, bExp time.Time
	var aAccept, bAccept, aDecl, bDecl *time.Time
	var meRegistered bool

	err = tx.QueryRow(ctx, getPotentialFriendsSQL, id, me).Scan(
		&acqA, &acqB, &pingA, &pingB, &aExp,
		&bExp, &aAccept, &bAccept, &aDecl, &bDecl, &meRegistered,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrNoNewFriendFound
	}
	if err != nil {
		return "", fmt.Errorf("[friend] read %s: %w", id, err)
	}

	// is the user entering this DB tx acq A or B ? No bad liars
	iAmA := me == acqA
	if !iAmA && me != acqB {
		return "", ErrImpostor
	}

	myExp, myAccept, myDecline := aExp, aAccept, aDecl
	stamp := acceptFriend_ASQL
	otherAccepted := bAccept != nil
	if !iAmA {
		myExp, myAccept, myDecline = bExp, bAccept, bDecl
		stamp = acceptFriend_BSQL
		otherAccepted = aAccept != nil
	}

	if !meRegistered {
		return "", ErrNotRegistered
	}

	if !time.Now().Before(myExp) {
		return "", ErrFriendReqExpired
	}
	if myDecline != nil {
		return "", ErrReqDecided
	}

	if myAccept == nil {
		if _, err := tx.Exec(ctx, stamp, id); err != nil {
			return "", fmt.Errorf("[friend] stamp accept: %s: %w", id, err)
		}
	}

	var friendID string
	if otherAccepted {
		if err := tx.QueryRow(ctx, upsertFriendSQL, acqA, acqB).Scan(&friendID); err != nil {
			return "", fmt.Errorf("[friend] create friendship %s: %w", id, err)
		}
		if _, err := tx.Exec(ctx, makeFriendPingSQL, friendID, pingA, pingB); err != nil {
			return "", fmt.Errorf("[friend] ribbon %s: %w", id, err)
		}
	}

	if err := tx.Commit(ctx); err != nil {
		return "", fmt.Errorf("[friend] commit %s: %w", id, err)
	}
	return friendID, nil
}

func (s *Store) DeclineFriend(ctx context.Context, me, id string) error {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("[friend] begin: %w", err)
	}
	defer tx.Rollback(ctx)

	var acqA, acqB, pingA, pingB string
	// 5-min window expiry
	var aExp, bExp time.Time
	var aAccept, bAccept, aDecl, bDecl *time.Time
	var meRegistered bool

	err = tx.QueryRow(ctx, getPotentialFriendsSQL, id, me).Scan(
		&acqA, &acqB, &pingA, &pingB, &aExp, &bExp,
		&aAccept, &bAccept, &aDecl, &bDecl, &meRegistered,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNoNewFriendFound
	}
	if err != nil {
		return fmt.Errorf("[friend] read %s: %w", id, err)
	}

	iAmA := me == acqA
	if !iAmA && me != acqB {
		return ErrImpostor
	}

	myExp, myAcc, myDec := aExp, aAccept, aDecl
	stamp := declineFriend_ASQL
	if !iAmA {
		myExp, myAcc, myDec = bExp, bAccept, bDecl
		stamp = declineFriend_BSQL
	}

	if !meRegistered {
		return ErrNotRegistered
	}

	if !time.Now().Before(myExp) {
		return ErrFriendReqExpired
	}
	if myAcc != nil || myDec != nil {
		return ErrReqDecided
	}

	if _, err := tx.Exec(ctx, stamp, id); err != nil {
		return fmt.Errorf("[friend] stamp decline %s: %w", id, err)
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("[friend] commit %s: %w", id, err)
	}
	return nil
}

const pendingFriendSQL = `
	WITH mine AS (
		SELECT p.id, p.distance_m, p.match_count, p.created_at,
		CASE WHEN p.acq_a = $1::uuid THEN p.acq_b ELSE p.acq_a END AS other_id,
		CASE WHEN p.acq_a = $1::uuid THEN p.ping_b ELSE p.ping_a END AS other_ping,
		CASE WHEN p.acq_a = $1::uuid THEN p.a_expires_at ELSE p.b_expires_at END AS my_expires,
		CASE WHEN p.acq_a = $1::uuid THEN p.a_accepted_at ELSE p.b_accepted_at END AS my_accept,
		CASE WHEN p.acq_a = $1::uuid THEN p.a_dismissed_at ELSE p.b_dismissed_at END AS my_dismissed,
		CASE WHEN p.acq_a = $1::uuid THEN p.a_declined_at ELSE p.b_declined_at END AS my_decline,
		CASE WHEN p.acq_a = $1::uuid THEN p.b_accepted_at ELSE p.a_accepted_at END AS other_accept
		FROM potential_friends p
		WHERE p.acq_a = $1::uuid OR p.acq_b = $1::uuid
	)
	SELECT 
	m.id, m.distance_m, m.match_count, m.created_at, m.my_expires, 
	(m.other_accept IS NOT NULL) AS other_accepted, m.other_id, 
	ou.handle, ou.avatar_url, COALESCE(pg.area, '')
	FROM mine m
	JOIN users ou ON ou.id = m.other_id
	LEFT JOIN pings pg ON pg.id = m.other_ping
	WHERE now() < m.my_expires
		AND m.my_accept IS NULL
		AND m.my_decline IS NULL
		AND m.my_dismissed IS NULL
	ORDER BY m.my_expires
	LIMIT 20;
`

const dismissFriendSQL = `
	UPDATE potential_friends SET
		a_dismissed_at = CASE WHEN acq_a = $2::uuid AND a_dismissed_at IS NULL
								THEN now() ELSE a_dismissed_at END,
		b_dismissed_at = CASE WHEN acq_b = $2::uuid AND b_dismissed_at END
	WHERE id = $1 AND (acq_a = $2::uuid OR acq_b = $2::uuid);
`

func (s *Store) DismissFriend(ctx context.Context, id, me string) error {
	tag, err := s.pool.Exec(ctx, dismissFriendSQL, id, me)
	if err != nil {
		return fmt.Errorf("[friend] dismiss %s: %w", id, err)
	}
	if tag.RowsAffected() == 0 {
		return ErrNoNewFriendFound
	}
	return nil
}

func (s *Store) PendingFriends(ctx context.Context, me string) ([]FriendRequest, error) {
	rows, err := s.pool.Query(ctx, pendingFriendSQL, me)
	if err != nil {
		return nil, fmt.Errorf("[friends] list pending: %w", err)
	}
	defer rows.Close()

	var out []FriendRequest
	for rows.Next() {
		var r FriendRequest
		if err := rows.Scan(
			&r.ID, &r.DistanceM, &r.MatchCount, &r.CreatedAt,
			&r.ExpiresAt, &r.OtherAccepted, &r.Other.UserID,
			&r.Other.Handle, &r.Other.AvatarURL, &r.Area,
		); err != nil {
			return nil, fmt.Errorf("[friend] scan: %w", err)
		}
		out = append(out, r)
	}
	return out, rows.Err()
}

const friendCardsSQL = `
	WITH mine AS (
		SELECT p.id, p.distance_m, p.match_count, p.created_at,
		CASE WHEN p.acq_a = $1::uuid THEN p.acq_b ELSE p.acq_a END AS other_id,
		CASE WHEN p.acq_a = $1::uuid THEN p.ping_b ELSE p.ping_a END AS other_ping,
		CASE WHEN p.acq_a = $1::uuid THEN p.a_expires_at ELSE p.b_expires_at END AS my_expires,
		CASE WHEN p.acq_a = $1::uuid THEN p.a_dismissed_at ELSE p.b_dismissed_at END AS my_dismissed,
		CASE WHEN p.acq_a = $1::uuid THEN p.a_accepted_at ELSE p.b_accepted_at END AS mine_accept,
		CASE WHEN p.acq_a = $1::uuid THEN p.b_accepted_at ELSE p.a_accepted_at END AS other_accept
		FROM potential_friends p
		WHERE p.acq_a = $1::uuid OR p.acq_b = $1::uuid
	)
	SELECT m.id, m.distance_m, m.match_count, m.created_at, m.my_expires,
		(m.other_accept IS NOT NULL) AS other_accepted,
		m.other_id, ou.handle, ou.avatar_url, COALESCE(pg.area, ''),
		m.mine_accept, m.other_accept
	FROM mine m
	JOIN users ou ON ou.id = m.other_id
	LEFT JOIN pings pg ON pg.id = m.other_ping
	WHERE m.my_dismissed IS NULL
	ORDER BY (m.my_expires > now()) DESC, m.my_expires ASC
	LIMIT 50;
`

func (s *Store) FriendInbox(ctx context.Context, me string) ([]FriendCardItem, error) {
	rows, err := s.pool.Query(ctx, friendCardsSQL, me)
	if err != nil {
		return nil, fmt.Errorf("[friend] inbox: %w", err)
	}
	defer rows.Close()

	now := time.Now()
	var out []FriendCardItem
	for rows.Next() {
		var item FriendCardItem
		var mineAccept, otherAccept *time.Time
		if err := rows.Scan(
			&item.ID, &item.DistanceM, &item.MatchCount, &item.CreatedAt,
			&item.ExpiresAt, &item.OtherAccepted, &item.Other.UserID,
			&item.Other.Handle, &item.Other.AvatarURL, &item.Area,
			&mineAccept, &otherAccept,
		); err != nil {
			return nil, fmt.Errorf("[friend] inbox scan: %w", err)
		}
		item.Status = friendStatus(mineAccept, otherAccept, item.ExpiresAt, now)
		out = append(out, item)
	}
	return out, rows.Err()
}
