package geo

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"
)

const (
	DefaultBase = "https://nominatim.openstreetmap.org"
	UserAgent   = "YeKe/1.0 (+https://github.com/tangafoo/ye-ke)"
	MinGap      = time.Second
	timeout     = 3 * time.Second
)

type Place struct {
	Street     *string  `json:"street"`
	Area       string   `json:"area"`
	State      string   `json:"state"`
	StateCode  string   `json:"state_code"`
	Localities []string `json:"localities"`
}

type call struct {
	done  chan struct{}
	place Place
	err   error
}

type Client struct {
	base string
	http *http.Client

	gate sync.Mutex
	last time.Time

	mu     sync.Mutex
	flight map[string]*call
}

func New(base string) *Client {
	if base == "" {
		base = DefaultBase
	}

	return &Client{
		base:   strings.TrimRight(base, "/"),
		http:   &http.Client{Timeout: timeout},
		flight: map[string]*call{},
	}
}

func (c *Client) Reverse(ctx context.Context, lat, lng float64) (Place, error) {
	key := fmt.Sprintf("%.5f,%.5f", lat, lng)

	c.mu.Lock()
	if cl, ok := c.flight[key]; ok {
		c.mu.Unlock()
		select {
		case <-cl.done:
			return cl.place, cl.err
		case <-ctx.Done():
			return Place{}, ctx.Err()
		}
	}
	cl := &call{done: make(chan struct{})}
	c.flight[key] = cl
	c.mu.Unlock()

	cl.place, cl.err = c.fetch(ctx, lat, lng)
	close(cl.done)

	c.mu.Lock()
	delete(c.flight, key)
	c.mu.Unlock()

	return cl.place, cl.err
}

func (c *Client) fetch(ctx context.Context, lat, lng float64) (Place, error) {
	c.gate.Lock()
	defer c.gate.Unlock()

	if wait := MinGap - time.Since(c.last); wait > 0 {
		select {
		case <-time.After(wait):
		case <-ctx.Done():
			return Place{}, ctx.Err()
		}
	}
	c.last = time.Now()

	uri := c.base + "/reverse?" +
		url.Values{
			"format":         {"jsonv2"},
			"lat":            {fmt.Sprintf("%.7f", lat)},
			"lon":            {fmt.Sprintf("%.7f", lng)},
			"zoom":           {"18"},
			"addressdetails": {"1"},
		}.Encode()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, uri, nil)
	if err != nil {
		return Place{}, fmt.Errorf("[geo] request: %w", err)
	}
	req.Header.Set("User-Agent", UserAgent)
	req.Header.Set("Accept-Language", "en")

	res, err := c.http.Do(req)
	if err != nil {
		return Place{}, fmt.Errorf("[geo] upstream: %w", err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return Place{}, fmt.Errorf("[geo] upstream %d", res.StatusCode)
	}

	body, err := io.ReadAll(io.LimitReader(res.Body, 1<<20))
	if err != nil {
		return Place{}, fmt.Errorf("[geo] read: %w", err)
	}
	return parse(body)
}

func parse(body []byte) (Place, error) {
	var raw struct {
		DisplayName string            `json:"display_name"`
		Address     map[string]string `json:"address"`
	}
	if err := json.Unmarshal(body, &raw); err != nil {
		return Place{}, fmt.Errorf("[geo] decode: %w", err)
	}

	addr := raw.Address
	road := first(addr, "road", "pedestrian", "suburb")
	city := first(addr, "city", "town", "state")
	area := first(addr, "town", "suburb", "village", "hamlet", "city", "city_district", "district", "locality")

	var street *string
	if road != "" {
		s := road
		if city != "" {
			s = road + ", " + city
		}
		street = &s
	} else if raw.DisplayName != "" {
		s := strings.TrimSpace(strings.Split(raw.DisplayName, ",")[0])
		if s != "" {
			street = &s
		}
	}

	localities := make([]string, 0, 7)
	seen := map[string]bool{}
	for _, key := range []string{"city", "town", "municipality", "city_district", "suburb", "district", "county"} {
		if v := strings.TrimSpace(addr[key]); v != "" && !seen[v] {
			seen[v] = true
			localities = append(localities, v)
		}
	}

	return Place{
		Street:     street,
		Area:       area,
		State:      addr["state"],
		StateCode:  strings.ToUpper(addr["ISO3166-2-lvl4"]),
		Localities: localities,
	}, nil
}

func first(addr map[string]string, keys ...string) string {
	for _, k := range keys {
		if v := strings.TrimSpace(addr[k]); v != "" {
			return v
		}
	}
	return ""
}
