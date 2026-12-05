package store

import (
	"context"
	"fmt"
)

type Grievance struct {
	UserID    string
	TicketID  string
	Host      string
	Subject   string
	Municipal string
	Location  string
	Lat       *float64 // nil = no pin, inserts NULL
	Lng       *float64
}

func (s *Store) LogGrievance(ctx context.Context, g Grievance) error {
	_, err := s.pool.Exec(ctx, `
	INSERT INTO grievances (user_id, 
	ticket_id, host, subject, municipal, 
	location, lat, lng) 
	VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
	ON CONFLICT (user_id, ticket_id) DO NOTHING;`,
		g.UserID, g.TicketID, g.Host, g.Subject, g.Municipal, g.Location, g.Lat, g.Lng)
	if err != nil {
		return fmt.Errorf("[DB grievances] log: %w", err)
	}
	return nil
}

func (s *Store) CountGrievancesToday(ctx context.Context, userID string) (int, error) {
	var count int
	err := s.pool.QueryRow(ctx, `
		SELECT count(*) FROM grievances
		WHERE user_id = $1 AND created_at >= date_trunc('day', now());
	`, userID).Scan(&count)
	if err != nil {
		return 0, fmt.Errorf("[DB grievances] count: %w", err)
	}
	return count, nil
}
