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
	Detail    string
	CpTyp     string
	Target    string
	Municipal string
	Location  string
	Lat       *float64 // nil = no pin, inserts NULL
	Lng       *float64
}

func (s *Store) LogGrievance(ctx context.Context, g Grievance) error {
	_, err := s.pool.Exec(ctx, `
	INSERT INTO grievances (user_id, 
	ticket_id, host, subject, detail, cp_typ, target, municipal, 
	location, lat, lng) 
	VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
	ON CONFLICT (user_id, ticket_id) DO NOTHING;`,
		g.UserID, g.TicketID, g.Host, g.Subject, g.Detail, g.CpTyp, g.Target,
		g.Municipal, g.Location, g.Lat, g.Lng)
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

// InsertGrievancePhoto records one grievance photo's R2 URLs. Photos live under
// the `grievances/<userId>/` R2 prefix; this row is the analytics handle (per
// user / per day). session_id correlates the photo to the submission attempt.
func (s *Store) InsertGrievancePhoto(ctx context.Context, userID, sessionID, imageURL, thumbURL string) error {
	_, err := s.pool.Exec(ctx, `
	INSERT INTO grievance_photos (user_id, session_id, image_url, thumb_url)
	VALUES ($1, $2, $3, $4);`, userID, sessionID, imageURL, thumbURL)
	if err != nil {
		return fmt.Errorf("[DB grievance_photos] insert: %w", err)
	}
	return nil
}
