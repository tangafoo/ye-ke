package store

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
)

type GeoCell struct {
	Cell       string
	Street     *string
	Area       string
	State      string
	StateCode  string
	Localities []string
	FetchedAt  time.Time
}

const getGeoCellSQL = `
	SELECT cell, street, area, state, state_code, localities, fetched_at FROM geo_cells
	WHERE cell = $1;
`

func (s *Store) GeoCell(ctx context.Context, cell string) (GeoCell, bool, error) {
	var g GeoCell
	var localities []byte

	err := s.pool.QueryRow(ctx, getGeoCellSQL, cell).Scan(&g.Cell, &g.Street, &g.Area, &g.State, &g.StateCode, &localities, &g.FetchedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return GeoCell{}, false, nil
	}

	if err != nil {
		return GeoCell{}, false, fmt.Errorf("[geo] read %s: %w", cell, err)
	}
	if err := json.Unmarshal(localities, &g.Localities); err != nil {
		return GeoCell{}, false, fmt.Errorf("[geo] parse localities %s: %w", cell, err)
	}
	return g, true, nil
}

const upsertGeoCellSQL = `
	INSERT INTO geo_cells (cell, street, area, state, state_code, localities, fetched_at) VALUES ($1, $2, $3, $4, $5, $6, now())
	ON CONFLICT (cell) DO UPDATE SET
		street = EXCLUDED.street,
		area = EXCLUDED.area,
		state = EXCLUDED.state,
		state_code = EXCLUDED.state_code,
		localities = EXCLUDED.localities,
		fetched_at = now();
`

func (s *Store) UpsertGeoCell(ctx context.Context, g GeoCell) error {
	localities, err := json.Marshal(g.Localities)
	if err != nil {
		return fmt.Errorf("[geo] malformed localities on UPSERT %s: %w", g.Cell, err)
	}
	if g.Localities == nil {
		localities = []byte("[]")
	}

	if _, err := s.pool.Exec(ctx, upsertGeoCellSQL, g.Cell, g.Street, g.Area, g.State, g.StateCode, localities); err != nil {
		return fmt.Errorf("[geo] db upsert %s: %w", g.Cell, err)
	}
	return nil
}
