package main

import (
	"byakugan/internal/scan"
	"byakugan/internal/store"
	"context"
	"encoding/json"
	"log"
	"net/http"
	"strconv"
	"time"
)

const geoCellPrec = 7

const geoTTL = 180 * 24 * time.Hour

type geoResponse struct {
	Street     *string  `json:"street"`
	Area       string   `json:"area"`
	State      string   `json:"state"`
	StateCode  string   `json:"state_code"`
	Localities []string `json:"localities"`
	Cell       string   `json:"cell"`
}

func (s *yekeServer) handleGeoReverse(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	lat, errLat := strconv.ParseFloat(q.Get("lat"), 64)
	lng, errLng := strconv.ParseFloat(q.Get("lng"), 64)

	if errLat != nil || errLng != nil {
		log.Printf("[geo] bad params lat=%q lng=%q", q.Get("lat"), q.Get("lng"))
		s.writeGeo(w, geoResponse{})
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 4*time.Second)
	defer cancel()

	cell := scan.CellAt(lat, lng, geoCellPrec)

	cached, ok, err := s.store.GeoCell(ctx, cell)
	if err != nil {
		log.Printf("%v", err)
	}
	if ok && time.Since(cached.FetchedAt) < geoTTL {
		s.writeGeo(w, fromGeoCell(cached))
		return
	}

	minLat, minLng, maxLat, maxLng := scan.CellBounds(cell)
	place, err := s.geocoder.Reverse(ctx, (minLat+maxLat)/2, (minLng+maxLng)/2)
	if err != nil {
		log.Printf("[geo] %s: %v", cell, err)
		if ok {
			s.writeGeo(w, fromGeoCell(cached))
			return
		}
		s.writeGeo(w, geoResponse{Cell: cell})
		return
	}

	answer := store.GeoCell{
		Cell:       cell,
		Street:     place.Street,
		Area:       place.Area,
		State:      place.State,
		StateCode:  place.StateCode,
		Localities: place.Localities,
	}
	if err := s.store.UpsertGeoCell(ctx, answer); err != nil {
		log.Printf("%v", err)
	}

	s.writeGeo(w, fromGeoCell(answer))

}

func (s *yekeServer) writeGeo(w http.ResponseWriter, body geoResponse) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public,max-age=86400")
	json.NewEncoder(w).Encode(body)
}

func fromGeoCell(g store.GeoCell) geoResponse {
	return geoResponse{
		Street:     g.Street,
		Area:       g.Area,
		State:      g.State,
		StateCode:  g.StateCode,
		Localities: g.Localities,
		Cell:       g.Cell,
	}
}
