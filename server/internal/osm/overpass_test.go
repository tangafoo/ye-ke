package osm

import (
	"context"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

// fakeOverpass answers like Overpass does for our query: a named street,
// converted POIs (missing tags come back as ""), and two admin areas.
const fakeOverpass = `{"elements":[
	{"type":"way","id":1,"center":{"lat":3.1465,"lon":101.7080},"tags":{"highway":"secondary","name":"Jalan Alor"}},
	{"type":"poi","id":10,"geometry":{"type":"Point","coordinates":[101.7081,3.1466]},
	 "tags":{"amenity":"restaurant","shop":"","club":"","tourism":"","artwork_type":""}},
	{"type":"poi","id":11,"geometry":{"type":"Point","coordinates":[101.7082,3.1467]},
	 "tags":{"amenity":"","shop":"cannabis","club":"","tourism":"","artwork_type":""}},
	{"type":"poi","id":12,"geometry":{"type":"Point","coordinates":[101.7083,3.1468]},
	 "tags":{"amenity":"","shop":"","club":"","tourism":"artwork","artwork_type":"graffiti"}},
	{"type":"poi","id":13,"geometry":{"type":"Point","coordinates":[]},"tags":{"amenity":"bar"}},
	{"type":"area","id":2,"tags":{"name":"Malaysia","admin_level":"2"}},
	{"type":"area","id":3,"tags":{"name":"Selangor","admin_level":"4"}},
	{"type":"area","id":4,"tags":{"name":"Petaling Jaya","admin_level":"8"}}
]}`

func newTestClient(endpoints ...string) *Client {
	c := New()
	c.endpoints = endpoints
	return c
}

func TestFetchSplitsFeaturesPOIsAreas(t *testing.T) {
	var gotQuery string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		r.ParseForm()
		gotQuery = r.Form.Get("data")
		w.Write([]byte(fakeOverpass))
	}))
	defer srv.Close()

	got, err := newTestClient(srv.URL).InBox(context.Background(), 3.1, 101.6, 3.2, 101.7, 3.15, 101.65)
	if err != nil {
		t.Fatal(err)
	}

	// the box filter and the is_in point made it into the query
	if !strings.Contains(gotQuery, "(3.100000,101.600000,3.200000,101.700000)") {
		t.Errorf("query is missing the box filter:\n%s", gotQuery)
	}
	if !strings.Contains(gotQuery, "is_in(3.150000,101.650000)") {
		t.Errorf("query is missing the is_in point:\n%s", gotQuery)
	}
	if !strings.Contains(gotQuery, "convert poi") {
		t.Errorf("InBox should fetch POIs:\n%s", gotQuery)
	}

	if len(got.Features) != 1 || got.Features[0].Tags["name"] != "Jalan Alor" {
		t.Errorf("features = %+v, want just Jalan Alor", got.Features)
	}

	// the POI with no coordinates is dropped
	wantKinds := []string{"restaurant", "shop:cannabis", "art:graffiti"}
	if len(got.POIs) != len(wantKinds) {
		t.Fatalf("got %d POIs, want %d: %+v", len(got.POIs), len(wantKinds), got.POIs)
	}
	for i, k := range wantKinds {
		if got.POIs[i].Kind != k {
			t.Errorf("POI %d kind = %q, want %q", i, got.POIs[i].Kind, k)
		}
	}
	if p := got.POIs[0]; p.Lat != 3.1466 || p.Lon != 101.7081 {
		t.Errorf("POI coordinates = %v,%v; want lat 3.1466, lon 101.7081 (GeoJSON order is lng,lat)", p.Lat, p.Lon)
	}

	// most local first
	var names []string
	for _, a := range got.Areas {
		names = append(names, a.Name)
	}
	if strings.Join(names, ",") != "Petaling Jaya,Selangor,Malaysia" {
		t.Errorf("areas = %v, want most local first", names)
	}
}

func TestAroundQuery(t *testing.T) {
	var gotQuery string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := url.ParseQuery(readAll(r))
		gotQuery = body.Get("data")
		w.Write([]byte(`{"elements":[]}`))
	}))
	defer srv.Close()

	if _, err := newTestClient(srv.URL).Around(context.Background(), 3.144, 101.696, 500); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(gotQuery, "(around:500,3.144000,101.696000)") {
		t.Errorf("query is missing the around filter:\n%s", gotQuery)
	}
	// cop scans don't pay for POIs; only the street cell fetch does
	if strings.Contains(gotQuery, "convert poi") || strings.Contains(gotQuery, ".p;") {
		t.Errorf("Around should not fetch POIs:\n%s", gotQuery)
	}
	if !strings.Contains(gotQuery, "is_in(3.144000,101.696000)") {
		t.Errorf("Around lost its is_in point (lat/lng after the POI slot):\n%s", gotQuery)
	}
}

func TestMirrorFailover(t *testing.T) {
	down := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusBadGateway)
	}))
	defer down.Close()
	up := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(fakeOverpass))
	}))
	defer up.Close()

	got, err := newTestClient(down.URL, up.URL).Around(context.Background(), 3.1, 101.7, 500)
	if err != nil {
		t.Fatalf("want failover to the second mirror, got %v", err)
	}
	if len(got.Features) != 1 {
		t.Errorf("features = %d, want 1 from the working mirror", len(got.Features))
	}
}

func TestNoFailoverOnBadQuery(t *testing.T) {
	calls := 0
	bad := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		w.WriteHeader(http.StatusBadRequest) // a broken query fails the same on every mirror
	}))
	defer bad.Close()

	if _, err := newTestClient(bad.URL, bad.URL).Around(context.Background(), 3.1, 101.7, 500); err == nil {
		t.Fatal("want an error for a 400")
	}
	if calls != 1 {
		t.Errorf("mirrors tried = %d, want 1 (a 400 isn't retried)", calls)
	}
}

func TestPOIKind(t *testing.T) {
	cases := []struct {
		tags map[string]string
		want string
	}{
		{map[string]string{"amenity": "restaurant", "shop": ""}, "restaurant"},
		{map[string]string{"amenity": "bar"}, "bar"},
		{map[string]string{"amenity": "", "shop": "cannabis"}, "shop:cannabis"},
		{map[string]string{"tourism": "artwork", "artwork_type": "mural"}, "art:mural"},
		{map[string]string{"amenity": "", "shop": "convenience"}, "shop:convenience"},
	}
	for _, c := range cases {
		if got := poiKind(c.tags); got != c.want {
			t.Errorf("poiKind(%v) = %q, want %q", c.tags, got, c.want)
		}
	}
}

func readAll(r *http.Request) string {
	b := new(strings.Builder)
	buf := make([]byte, 4096)
	for {
		n, err := r.Body.Read(buf)
		b.Write(buf[:n])
		if err != nil {
			return b.String()
		}
	}
}
