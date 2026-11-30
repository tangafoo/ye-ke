package mapillary

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"

	"github.com/paulmach/orb"
	"github.com/paulmach/orb/encoding/mvt"
	"github.com/paulmach/orb/maptile"
)

const tileZoom = 14

type Point struct{ Lat, Lng float64 }

type Sequence struct {
	ID   string
	Foot bool
	Path []Point
}

func tilesIn(box orb.Bound) []maptile.Tile {
	tl := maptile.At(orb.Point{box.Min.Lon(), box.Max.Lat()}, tileZoom)
	br := maptile.At(orb.Point{box.Max.Lon(), box.Min.Lat()}, tileZoom)

	var out []maptile.Tile
	for x := tl.X; x <= br.X; x++ {
		for y := tl.Y; y <= br.Y; y++ {
			out = append(out, maptile.New(x, y, tileZoom))
		}
	}
	return out
}

func pathIn(g orb.Geometry, box orb.Bound) []Point {
	var lines []orb.LineString

	switch v := g.(type) {
	case orb.LineString:
		lines = []orb.LineString{v}
	case orb.MultiLineString:
		lines = v
	}

	var out []Point
	for _, l := range lines {
		for _, p := range l {
			if box.Contains(p) {
				out = append(out, Point{Lat: p.Lat(), Lng: p.Lon()})
			}
		}
	}
	return out
}

func (c *Client) tile(ctx context.Context, t maptile.Tile) (mvt.Layers, error) {
	u := fmt.Sprintf("%s/%d/%d/%d?access_token=%s", c.tilesURL, t.Z, t.X, t.Y, url.QueryEscape(c.token))

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return nil, err
	}
	resp, err := c.http.Do(req)
	if err != nil {
		var ue *url.Error
		if errors.As(err, &ue) {
			err = ue.Err
		}
		return nil, fmt.Errorf("[mapillary] tile %d/%d/%d: %w", t.Z, t.X, t.Y, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("[mapillary] tile %d/%d/%d: status %d", t.Z, t.X, t.Y, resp.StatusCode)
	}

	b, err := io.ReadAll(io.LimitReader(resp.Body, maxBody))
	if err != nil {
		return nil, err
	}

	layers, err := mvt.Unmarshal(b)
	if errors.Is(err, mvt.ErrDataIsGZipped) {
		layers, err = mvt.UnmarshalGzipped(b)
	}
	if err != nil {
		return nil, fmt.Errorf("[mapillary] tile %d/%d/%d: %w", t.Z, t.X, t.Y, err)
	}
	layers.ProjectToWGS84(t)
	return layers, nil
}

func (c *Client) SequencesIn(ctx context.Context, minLat, minLng, maxLat, maxLng float64) ([]Sequence, error) {
	if c == nil {
		return nil, ErrNoToken
	}
	box := orb.Bound{Min: orb.Point{minLng, minLat}, Max: orb.Point{maxLng, maxLat}}
	byID := map[string]*Sequence{}

	var order []string
	for _, t := range tilesIn(box) {
		layers, err := c.tile(ctx, t)
		if err != nil {
			return nil, err
		}
		for _, l := range layers {
			if l.Name != "sequence" {
				continue
			}
			for _, f := range l.Features {
				id, _ := f.Properties["id"].(string)
				path := pathIn(f.Geometry, box)
				if id == "" || len(path) == 0 {
					continue
				}

				s := byID[id]
				if s == nil {
					foot, _ := f.Properties["foot"].(bool)
					s = &Sequence{ID: id, Foot: foot}
					byID[id] = s
					order = append(order, id)
				}
				s.Path = append(s.Path, path...)
			}
		}
	}

	out := make([]Sequence, 0, len(order))
	for _, id := range order {
		out = append(out, *byID[id])
	}
	return out, nil
}
