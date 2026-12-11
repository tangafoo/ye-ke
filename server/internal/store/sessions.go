package store

import (
	"context"
	"errors"
	"fmt"
	"log"

	"github.com/jackc/pgx/v5"
)

func (s *Store) CreateSession(ctx context.Context, userID, tokenHash, device string) error {
	if _, err := s.pool.Exec(ctx,
		`INSERT INTO user_sessions (user_id, token_hash, device) VALUES ($1, $2, $3);`, userID, tokenHash, device); err != nil {
		return fmt.Errorf("create session: %w", err)
	}
	return nil
}

func (s *Store) UserForToken(ctx context.Context, tokenHash string) (string, bool, error) {
	var userID string
	var registered bool
	if err := s.pool.QueryRow(ctx,
		`SELECT s.user_id, (u.kind = 'registered') FROM user_sessions s
		JOIN users u ON u.id = s.user_id
		WHERE s.token_hash = $1 AND s.revoked_at IS NULL AND u.deleted_at IS NULL;`,
		tokenHash).Scan(&userID, &registered); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			// Unknown or revoked token - continuing anonymously
			return "", false, nil
		}
		return "", false, fmt.Errorf("[identifying user...] from token: %w", err)
	}

	// Update last seen - main importance for this func is returning userID not last-seen stamping
	if _, err := s.pool.Exec(ctx,
		`UPDATE user_sessions SET last_seen = now()
	WHERE token_hash = $1 AND revoked_at IS NULL AND last_seen < now() - interval '10 minutes';`,
		tokenHash); err != nil {
		log.Printf("[user_session] last seen couldn't be stamped: %v", err)
		return userID, registered, nil
	}

	if _, err := s.pool.Exec(ctx,
		`UPDATE users SET last_seen = now() WHERE id = $1 AND last_seen < now() - interval '10 minutes';`, userID); err != nil {
		log.Printf("[user] last seen couldn't be stamped: %v", err)
		return userID, registered, nil
	}

	return userID, registered, nil
}

func (s *Store) RevokeSession(ctx context.Context, tokenHash string) error {
	if _, err := s.pool.Exec(ctx,
		`UPDATE user_sessions SET revoked_at = now()
		WHERE token_hash = $1 AND revoked_at IS NULL;`, tokenHash); err != nil {
		return fmt.Errorf("[logging out...] revoke session: %w", err)
	}
	return nil
}
