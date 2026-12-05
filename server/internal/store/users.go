package store

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

var (
	ErrHandleTaken = errors.New("handle taken")
	ErrNoEffect    = errors.New("already linked or userID doesnt exist")
)

type Profile struct {
	ID        string `json:"id"`
	Handle    string `json:"handle"`
	AnonName  string `json:"anon_name"`
	Kind      string `json:"kind"`
	IsAdmin   bool   `json:"is_admin"`
	AvatarURL string `json:"avatar_url"` // "" = never set; the app shows its placeholder
}

func (s *Store) Profile(ctx context.Context, userID string) (Profile, error) {
	var p Profile
	err := s.pool.QueryRow(ctx,
		`SELECT id, handle, anon_name, kind, is_admin, avatar_url FROM users WHERE id = $1 AND deleted_at IS NULL;`, userID).Scan(&p.ID, &p.Handle, &p.AnonName, &p.Kind, &p.IsAdmin, &p.AvatarURL)
	if err != nil {
		return Profile{}, fmt.Errorf("profile: %w", err)
	}
	return p, nil
}

// SetAvatar points the user's avatar at a freshly stored object. The URL is a
// column, not a ledger photo: avatars carry no location and never show on the
// map. Guarded on deleted_at so a retired row stops changing.
func (s *Store) SetAvatar(ctx context.Context, userID, url string) error {
	tag, err := s.pool.Exec(ctx,
		`UPDATE users SET avatar_url = $2 WHERE id = $1 AND deleted_at IS NULL;`, userID, url)
	if err != nil {
		return fmt.Errorf("set avatar: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return ErrNoEffect
	}
	return nil
}

// ClearAvatar drops the pointer to the profile picture. No object is deleted:
// avatars are immutable, cached R2 objects (and DeleteUser doesn't touch blobs
// either), so the URL column is the only record the app actually reads. A
// repeat delete is a no-op, which keeps the endpoint idempotent.
func (s *Store) ClearAvatar(ctx context.Context, userID string) error {
	_, err := s.pool.Exec(ctx,
		`UPDATE users SET avatar_url = '' WHERE id = $1 AND deleted_at IS NULL;`, userID)
	if err != nil {
		return fmt.Errorf("clear avatar: %w", err)
	}
	return nil
}

// CreateAnonymousUser inserts a fresh anonymous user and its first session
// together. A user without a session is unusable and a session without a user
// is invalid, so they commit or fail as one.
func (s *Store) CreateAnonymousUser(ctx context.Context, tokenHash, anonName, device string) (string, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return "", fmt.Errorf("[troubling connecting db] begin anonymous user creation: %w", err)
	}
	defer tx.Rollback(ctx)

	var id string
	if err := tx.QueryRow(ctx,
		`INSERT INTO users (anon_name) VALUES ($1) RETURNING id;`,
		anonName).Scan(&id); err != nil {
		return "", fmt.Errorf("create anonymous user: %w", err)
	}
	if _, err := tx.Exec(ctx,
		`INSERT INTO user_sessions (user_id, token_hash, device) VALUES ($1, $2, $3);`, id, tokenHash, device); err != nil {
		return "", fmt.Errorf("create first session: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return "", fmt.Errorf("commit anonymous user: %w", err)
	}

	return id, nil
}

// LinkAccount attaches a handle + password to an existing anonymous row. Guarded
// on handle = ” so a stale client cannot silently swap someone's handle.
func (s *Store) LinkAccount(ctx context.Context, userID, handle, passwordHash string) error {
	tag, err := s.pool.Exec(ctx,
		`UPDATE users SET handle = lower($1), password_hash = $2, kind = 'registered'
		WHERE id = $3 AND handle = '' AND deleted_at IS NULL;`, handle, passwordHash, userID)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			return ErrHandleTaken
		}
		return fmt.Errorf("making account for anon: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return ErrNoEffect
	}

	return nil
}

func (s *Store) Credentials(ctx context.Context, handle string) (userID, passwordHash string, err error) {
	err = s.pool.QueryRow(ctx,
		`SELECT id, password_hash FROM users WHERE handle = lower($1) AND deleted_at IS NULL AND handle <> '';`, handle).Scan(&userID, &passwordHash)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", "", nil
	}
	if err != nil {
		return "", "", fmt.Errorf("credentials: %w", err)
	}

	return userID, passwordHash, nil
}

// HandleExists reports whether a live (non-deleted) account owns the handle.
func (s *Store) HandleExists(ctx context.Context, handle string) (bool, error) {
	var n int
	err := s.pool.QueryRow(ctx,
		`SELECT count(*) FROM users WHERE handle = lower($1) AND deleted_at IS NULL AND handle <> '';`, handle).Scan(&n)
	if err != nil {
		return false, fmt.Errorf("handle exists: %w", err)
	}
	return n > 0, nil
}

// (Soft) Delete User
func (s *Store) DeleteUser(ctx context.Context, userID string) error {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin delete user: %w", err)
	}
	defer tx.Rollback(ctx)

	if _, err := tx.Exec(ctx,
		`UPDATE users SET deleted_at = now(), password_hash = ''
		WHERE id = $1 AND deleted_at IS NULL;`, userID); err != nil {
		return fmt.Errorf("delete user: %w", err)
	}
	if _, err := tx.Exec(ctx,
		`UPDATE user_sessions SET revoked_at = now()
			WHERE user_id = $1 AND revoked_at IS NULL;`, userID); err != nil {
		return fmt.Errorf("revoke session: %w", err)
	}
	return tx.Commit(ctx)
}
