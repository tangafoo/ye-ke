package store

import (
	"context"
	"fmt"
)

// PersonalData is the complainant's saved identity block (grievance pre-fill).
// Pointers so NULL round-trips: nil = never saved / removed.
//
// PII: these columns are read ONLY by GetPersonalData (own-scoped endpoint).
// No other query selects them — profile, pings, photos and admin all use
// explicit column lists that exclude them.
type PersonalData struct {
	FullName   *string
	IC         *string
	PassportNo *string
	Phone      *string
	Email      *string
}

// HasAny reports whether anything is saved (drives the profile row's visibility).
func (p PersonalData) HasAny() bool {
	return p.FullName != nil ||
		p.IC != nil ||
		p.PassportNo != nil ||
		p.Phone != nil ||
		p.Email != nil
}

func (s *Store) GetPersonalData(ctx context.Context, userID string) (PersonalData, error) {
	var p PersonalData
	err := s.pool.QueryRow(ctx,
		`SELECT full_name, ic, passport_no, phone, email FROM users WHERE id = $1 AND deleted_at IS NULL;`,
		userID).Scan(&p.FullName, &p.IC, &p.PassportNo, &p.Phone, &p.Email)
	if err != nil {
		return PersonalData{}, fmt.Errorf("[DB personal_data] get: %w", err)
	}
	return p, nil
}

func (s *Store) SetPersonalData(ctx context.Context, userID string, p PersonalData) error {
	_, err := s.pool.Exec(ctx,
		`UPDATE users SET full_name = $2, ic = $3, passport_no = $4, phone = $5, email = $6
		 WHERE id = $1 AND deleted_at IS NULL;`,
		userID, p.FullName, p.IC, p.PassportNo, p.Phone, p.Email)
	if err != nil {
		return fmt.Errorf("[DB personal_data] set: %w", err)
	}
	return nil
}

func (s *Store) ClearPersonalData(ctx context.Context, userID string) error {
	_, err := s.pool.Exec(ctx,
		`UPDATE users SET full_name = NULL, ic = NULL, passport_no = NULL, phone = NULL, email = NULL
		 WHERE id = $1 AND deleted_at IS NULL;`, userID)
	if err != nil {
		return fmt.Errorf("[DB personal_data] clear: %w", err)
	}
	return nil
}
