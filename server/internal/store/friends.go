package store

import (
	"context"
	"fmt"
	"math"
)

const FriendRadiusM = 50.0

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
	),
	neighbours AS (
		SELECT DISTINCT ON (p.user_id)
			p.id, p.user_id, p.created_at, p.lat, p.lng
		FROM pings p, config c
		WHERE p.user_id <> $1::uuid
			AND p.lat BETWEEN $3 AND $4
			AND p.lng BETWEEN $5 AND $6
			AND p.created_at > now() - c.window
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
								THEN NULL ELSE potential_friends.b_declined_at END;
`
