package scan

import "testing"

func TestCellBounds(t *testing.T) {
	// the geohash spec's worked example: u4pruy contains (57.64911, 10.40744)
	minLat, minLng, maxLat, maxLng := CellBounds("u4pruy")
	if !(minLat <= 57.64911 && 57.64911 <= maxLat && minLng <= 10.40744 && 10.40744 <= maxLng) {
		t.Fatalf("u4pruy box %v,%v → %v,%v doesn't contain the spec's point", minLat, minLng, maxLat, maxLng)
	}

	// round trip: a point's own cell contains the point
	lat, lng := 3.1460, 101.7075
	minLat, minLng, maxLat, maxLng = CellBounds(geohash(lat, lng, 5))
	if !(minLat <= lat && lat <= maxLat && minLng <= lng && lng <= maxLng) {
		t.Fatalf("Bukit Bintang's own cell %v,%v → %v,%v doesn't contain it", minLat, minLng, maxLat, maxLng)
	}
}

func TestCellsCovering(t *testing.T) {
	lat, lng := 3.1460, 101.7075 // Bukit Bintang
	small := CellsCovering(lat, lng, 500, 5)
	if small[0] != geohash(lat, lng, 5) {
		t.Fatalf("first cell = %s, want the tap's own", small[0])
	}
	big := CellsCovering(lat, lng, 3000, 5)
	if len(big) < len(small) || len(big) > 9 {
		t.Fatalf("3 km touches %d cells (500 m: %d), want ≥ small and ≤ 9", len(big), len(small))
	}

	// every point on the circle's edge must fall in one of the cells
	seen := map[string]bool{}
	for _, c := range big {
		seen[c] = true
	}
	d := 3000 / 111_320.0
	for _, p := range [][2]float64{{lat + d, lng}, {lat - d, lng}, {lat, lng + d}, {lat, lng - d}} {
		if c := geohash(p[0], p[1], 5); !seen[c] {
			t.Fatalf("edge point %v is in cell %s, missing from %v", p, c, big)
		}
	}
}
