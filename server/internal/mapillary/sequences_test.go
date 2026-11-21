package mapillary

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/paulmach/orb"
	"github.com/paulmach/orb/encoding/mvt"
	"github.com/paulmach/orb/geojson"
	"github.com/paulmach/orb/maptile"
)

// run is a fake capture run, as lng/lat points.
type run struct {
	id   string
	foot bool
	line orb.LineString
}

// fakeTiles serves each requested tile with the runs' points that fall in it,
// like Mapillary clips a run at tile edges, plus an "image" layer we ignore.
func fakeTiles(t *testing.T, runs []run, hits *int) *httptest.Server {
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		*hits++
		var z, x, y uint32
		if _, err := fmt.Sscanf(r.URL.Path, "/%d/%d/%d", &z, &x, &y); err != nil {
			t.Errorf("bad tile path %q", r.URL.Path)
			return
		}
		if r.URL.Query().Get("access_token") != "tok" {
			t.Errorf("token missing from tile request")
		}
		tile := maptile.New(x, y, maptile.Zoom(z))
		bound := tile.Bound()

		seqs := geojson.NewFeatureCollection()
		for _, rn := range runs {
			var in orb.LineString
			for _, p := range rn.line {
				if bound.Contains(p) {
					in = append(in, p)
				}
			}
			if len(in) < 2 {
				continue
			}
			f := geojson.NewFeature(in)
			f.Properties["id"] = rn.id
			f.Properties["foot"] = rn.foot
			seqs.Append(f)
		}
		imgs := geojson.NewFeatureCollection()
		imgs.Append(geojson.NewFeature(bound.Center()))

		layers := mvt.NewLayers(map[string]*geojson.FeatureCollection{"sequence": seqs, "image": imgs})
		layers.ProjectToTile(tile)
		b, err := mvt.Marshal(layers)
		if err != nil {
			t.Fatal(err)
		}
		w.Write(b)
	}))
}

func testClient(srvURL string) *Client {
	c := New("tok")
	c.tilesURL = srvURL
	return c
}

func TestTilesIn(t *testing.T) {
	// a box well inside one z13 tile
	center := maptile.At(orb.Point{101.7075, 3.1460}, tileZoom).Center()
	small := orb.Bound{Min: orb.Point{center.Lon() - 0.001, center.Lat() - 0.001}, Max: orb.Point{center.Lon() + 0.001, center.Lat() + 0.001}}
	if got := tilesIn(small); len(got) != 1 {
		t.Errorf("small box touches %d tiles, want 1", len(got))
	}

	// a box straddling a tile corner touches 2×2
	corner := maptile.At(orb.Point{101.7075, 3.1460}, tileZoom).Bound().Min
	straddle := orb.Bound{Min: orb.Point{corner.Lon() - 0.001, corner.Lat() - 0.001}, Max: orb.Point{corner.Lon() + 0.001, corner.Lat() + 0.001}}
	if got := tilesIn(straddle); len(got) != 4 {
		t.Errorf("corner box touches %d tiles, want 4", len(got))
	}
}

func TestSequencesIn(t *testing.T) {
	// box around a tile edge so the "long" walk is split across two tiles
	edge := maptile.At(orb.Point{101.7075, 3.1460}, tileZoom).Bound().Max.Lon()
	minLat, maxLat := 3.140, 3.150
	minLng, maxLng := edge-0.01, edge+0.01

	runs := []run{
		{"long", true, orb.LineString{{edge - 0.008, 3.145}, {edge - 0.004, 3.145}, {edge + 0.004, 3.145}, {edge + 0.008, 3.145}}},
		{"drive", false, orb.LineString{{edge - 0.006, 3.141}, {edge - 0.006, 3.149}}},
		{"away", false, orb.LineString{{edge - 0.006, 3.160}, {edge - 0.006, 3.170}}}, // north of the box
	}
	hits := 0
	srv := fakeTiles(t, runs, &hits)
	defer srv.Close()

	got, err := testClient(srv.URL).SequencesIn(context.Background(), minLat, minLng, maxLat, maxLng)
	if err != nil {
		t.Fatal(err)
	}
	if hits != 2 {
		t.Errorf("fetched %d tiles, want 2 (the box spans one tile edge)", hits)
	}

	byID := map[string]Sequence{}
	for _, s := range got {
		if _, dup := byID[s.ID]; dup {
			t.Errorf("run %s returned twice; pieces from two tiles should merge", s.ID)
		}
		byID[s.ID] = s
	}
	if len(byID) != 2 {
		t.Fatalf("got runs %v, want long + drive (away is outside the box)", got)
	}
	long := byID["long"]
	if !long.Foot || len(long.Path) != 4 {
		t.Errorf("long = foot %v, %d points; want a walk with all 4 points from both tiles", long.Foot, len(long.Path))
	}
	if byID["drive"].Foot {
		t.Errorf("drive should not be a walk")
	}
	for _, p := range long.Path {
		if p.Lat < minLat || p.Lat > maxLat || p.Lng < minLng || p.Lng > maxLng {
			t.Errorf("point %+v is outside the box", p)
		}
		if p.Lat < 3.1449 || p.Lat > 3.1451 {
			t.Errorf("point %+v lost its latitude in projection (want ≈3.145)", p)
		}
	}
}

func TestSequencesInNoToken(t *testing.T) {
	var c *Client
	if _, err := c.SequencesIn(context.Background(), 3.14, 101.69, 3.15, 101.70); err != ErrNoToken {
		t.Fatalf("err = %v, want ErrNoToken", err)
	}
}

func TestTileErrorsHideToken(t *testing.T) {
	// a server that's gone: the network error must not print the URL (it holds the token)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {}))
	srv.Close()
	c := New("secret-token")
	c.tilesURL = srv.URL
	_, err := c.SequencesIn(context.Background(), 3.14, 101.69, 3.141, 101.691)
	if err == nil {
		t.Fatal("want an error from a dead server")
	}
	if strings.Contains(err.Error(), "secret-token") {
		t.Errorf("error leaks the token: %v", err)
	}

	// a non-200 is an error too
	bad := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusForbidden)
	}))
	defer bad.Close()
	c.tilesURL = bad.URL
	if _, err := c.SequencesIn(context.Background(), 3.14, 101.69, 3.141, 101.691); err == nil || !strings.Contains(err.Error(), "403") {
		t.Errorf("err = %v, want a 403 error", err)
	}
}
