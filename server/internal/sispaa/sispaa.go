package sispaa

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync/atomic"
	"time"

	"golang.org/x/net/html"
)

const defaultUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
	"AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"

var (
	ErrShape       = errors.New("[sispaa] site shape has been updated. we are now outdated. Damn.")
	ErrHostCaptcha = errors.New("[sispaa] unexpected captcha.")
	ErrValidation  = errors.New("[sispaa] form submitted. Got back form again.")
	ErrOTP         = errors.New("[sispaa] otp pathways rejected.")
	ErrNoTicket    = errors.New("[sispaa] No ticket found on suc submit.")
	ErrCapped      = errors.New("[sispaa] daily cap for greivances reached.")
)

// otpVerified counts OTP verifications that SISPAA accepted. Process-local,
// like the rest of the grievance counters; exposes a snapshot for metrics.
var otpVerified atomic.Int64

func OTPVerifiedCount() int64 { return otpVerified.Load() }

type Option struct {
	Value    string
	Label    string
	Selected bool
}

type Form struct {
	Action  string
	Fields  map[string]string
	Selects map[string][]Option
}

func (f Form) Token() string { return f.Fields["org.apache.struts.taglib.html.TOKEN"] }

func (s *Session) Submission() Submission { return s.sub }

func ParseLatLng(s string) (*float64, *float64) {
	parts := strings.SplitN(s, ",", 2)
	if len(parts) != 2 {
		return nil, nil
	}
	lat, err := strconv.ParseFloat(strings.TrimSpace(parts[0]), 64)
	if err != nil {
		return nil, nil
	}
	lng, err := strconv.ParseFloat(strings.TrimSpace(parts[1]), 64)
	if err != nil {
		return nil, nil
	}
	return &lat, &lng
}

func (f Form) Selected(name string) string {
	opts := f.Selects[name]
	for _, o := range opts {
		if o.Selected {
			return o.Value
		}
	}
	if len(opts) > 0 {
		return opts[0].Value
	}
	return ""
}

type OTPTemplate struct {
	EmailSlot,
	MobileSlot,
	MagicName,
	MagicValue,
	VerifyParam string
}

type Submission struct {
	Type, Subject, Detail string
	Name, DocTyp, DocNo   string
	Mobile, Email, Phone  string
	Location, LatLng      string
	Municipal             string
	TargetID, TargetOri   string
	Cascade               map[string]string
}

type Ticket struct{ ID string }

type Client struct {
	base, ua string
	timeout  time.Duration
}

type Session struct {
	hc  *http.Client
	f   Form
	t   OTPTemplate
	sub Submission
}

func New(base string) *Client {
	return &Client{base: strings.TrimRight(base, "/"), ua: defaultUserAgent, timeout: 60 * time.Second}
}

func (c *Client) Begin(ctx context.Context, sub Submission) (*Session, error) {
	hc, err := c.session()
	if err != nil {
		return nil, err
	}
	doc, err := c.render(ctx, hc)
	if err != nil {
		return nil, err
	}
	if strings.Contains(doc, "data-sitekey") {
		return nil, ErrHostCaptcha
	}
	f, err := ParseForm(doc)
	if err != nil {
		return nil, err
	}
	t, err := ParseOTPTemplate(doc)
	if err != nil {
		return nil, err
	}
	if err := c.sendOTP(ctx, hc, t, sub.Email, sub.Mobile); err != nil {
		return nil, err
	}
	return &Session{hc: hc, f: f, t: t, sub: sub}, nil
}

func (c *Client) Finish(ctx context.Context, s *Session, code string) (Ticket, error) {
	verifyStart := time.Now()
	if err := c.verifyOTP(ctx, s.hc, s.t, code); err != nil {
		return Ticket{}, err
	}
	otpVerified.Add(1)
	log.Printf("[sispaa] stage=otp_verified elapsed_ms=%d", time.Since(verifyStart).Milliseconds())
	v := url.Values{}
	for k, val := range s.f.Fields {
		v.Set(k, val)
	}
	for name := range s.f.Selects {
		if sel := s.f.Selected(name); sel != "" {
			v.Set(name, sel)
		}
	}
	sub := s.sub
	v.Set("cpTyp", sub.Type)
	v.Set("cpSubject", sub.Subject)
	v.Set("cpDetail", sub.Detail)
	v.Set("rqName", sub.Name)
	v.Set("rqDocTyp", sub.DocTyp)
	v.Set("rqDocNo", sub.DocNo)
	v.Set("rqMobile", sub.Mobile)
	v.Set("rqEmail", sub.Email)
	v.Set("rqPhone", sub.Phone)
	v.Set("cpLocation", sub.Location)
	v.Set("cpLatLng", sub.LatLng)
	v.Set("cpTarget", sub.TargetID)
	v.Set("cpTargetOri", sub.TargetOri)
	v.Set("cpTargetDisp", sub.Municipal)

	for k, val := range sub.Cascade {
		v.Set(k, val)
	}
	v.Set("OTPhidden", "1")
	v.Set("OTPUserHidden", code)

	base, err := url.Parse(c.base + "/")
	if err != nil {
		return Ticket{}, fmt.Errorf("[sispaa] base url: %w", err)
	}
	ref, err := url.Parse(s.f.Action)
	if err != nil {
		return Ticket{}, fmt.Errorf("[sispaa] action url: %w", err)
	}
	target := base.ResolveReference(ref).String()

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, target, strings.NewReader(v.Encode()))
	if err != nil {
		return Ticket{}, fmt.Errorf("[sispaa] build save: %w", err)
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("User-Agent", c.ua)
	req.Header.Set("Referer", c.base+"/sdmscasepool/SdmsCasePool/add.do")
	res, err := s.hc.Do(req)
	if err != nil {
		return Ticket{}, fmt.Errorf("[sispaa] save: %w", err)
	}
	defer res.Body.Close()
	b, err := io.ReadAll(io.LimitReader(res.Body, 4<<20))
	if err != nil {
		return Ticket{}, fmt.Errorf("[sispaa] read save: %w", err)
	}
	body := string(b)
	log.Printf(
		"[sispaa] stage=save_response status=%d bytes=%d path=%s",
		res.StatusCode,
		len(body),
		res.Request.URL.Path,
	)
	tk, err := readTicket(body)
	switch {
	case err == nil:
		log.Printf("[sispaa] stage=ticket_parsed ticket=%s", tk.ID)
	case errors.Is(err, ErrValidation):
		log.Printf("[sispaa] stage=ticket_parse_failed reason=validation")
	case errors.Is(err, ErrNoTicket):
		log.Printf("[sispaa] stage=ticket_parse_failed reason=no_marker")
		if os.Getenv("SISPAA_DEBUG_DUMP") == "1" {
			cleanupDebugDumps(24 * time.Hour)
			if path, dumpErr := dumpDebugBody(body); dumpErr == nil {
				log.Printf("[sispaa] stage=ticket_page_dumped path=%s", path)
			}
		} else {
			log.Printf("[sispaa] set SISPAA_DEBUG_DUMP=1 to capture the unparsed page")
		}
	}
	return tk, err
}

// cleanupDebugDumps removes stale success-page dumps so PII never accumulates.
func cleanupDebugDumps(maxAge time.Duration) {
	entries, err := os.ReadDir(os.TempDir())
	if err != nil {
		return
	}
	cutoff := time.Now().Add(-maxAge)
	for _, e := range entries {
		if e.IsDir() || !strings.HasPrefix(e.Name(), "sispaa-success-") {
			continue
		}
		info, err := e.Info()
		if err != nil || info.ModTime().After(cutoff) {
			continue
		}
		_ = os.Remove(filepath.Join(os.TempDir(), e.Name()))
	}
}

// dumpDebugBody keeps the unparsed success page for pinning ticketRE. The body
// can contain complainant PII, so it goes to a private temp file, not the log.
func dumpDebugBody(body string) (string, error) {
	f, err := os.CreateTemp("", "sispaa-success-*.html")
	if err != nil {
		return "", err
	}
	if _, err := f.WriteString(body); err != nil {
		f.Close()
		return "", err
	}
	if err := f.Close(); err != nil {
		return "", err
	}
	return f.Name(), nil
}

// Ticket sources on the live success page, most authoritative first:
//  1. the print link: ticket.do?cpId=" + "PCB.371149"
//  2. the sentence: <strong>PCB.371149</strong> is your feedback reference ID
//  3. label-then-value: "ID Tiket : PCB.371146" (email)
//  4. a bare PCB.* id as a last resort.
var ticketPatterns = []*regexp.Regexp{
	regexp.MustCompile(`(?i)cpId\s*=\s*(?:"\s*\+\s*")?["']?([A-Z0-9][A-Z0-9./-]{5,})`),
	regexp.MustCompile(`(?i)([A-Z0-9][A-Z0-9./-]{5,})\s*(?:</strong>\s*)?is\s+your\s+feedback\s+reference\s+ID`),
	regexp.MustCompile(`(?i)(?:ID\s*Tiket|Tiket\s*Id|No\.?\s*Tiket|No\.?\s*Rujukan|Ticket\s*ID|Reference\s*No\.?|feedback\s+reference\s+ID)\s*(?:adalah|is)?\s*[:#]?\s*([A-Z0-9][A-Z0-9./-]{5,})`),
	regexp.MustCompile(`(?i)\b(PCB\.[0-9]{4,})\b`),
}

func readTicket(body string) (Ticket, error) {
	if strings.Contains(body, `name="sdmsCasePoolForm"`) {
		return Ticket{}, ErrValidation
	}
	if tk, ok := matchTicket(body); ok {
		return tk, nil
	}
	// The success page is an HTML table: label, ":" and value can sit in
	// separate cells, so raw-body matching misses it. Retry on visible text.
	if text, err := htmlToText(body); err == nil {
		if tk, ok := matchTicket(text); ok {
			return tk, nil
		}
	}
	return Ticket{}, ErrNoTicket
}

func matchTicket(s string) (Ticket, bool) {
	for _, re := range ticketPatterns {
		m := re.FindStringSubmatch(s)
		if m == nil {
			continue
		}
		id := strings.TrimRight(m[1], "./-")
		if id != "" {
			return Ticket{ID: id}, true
		}
	}
	return Ticket{}, false
}

func htmlToText(body string) (string, error) {
	root, err := html.Parse(strings.NewReader(body))
	if err != nil {
		return "", err
	}
	text := strings.ReplaceAll(textContent(root), "\u00a0", " ")
	return strings.Join(strings.Fields(text), " "), nil
}

func (c *Client) session() (*http.Client, error) {
	jar, err := cookiejar.New(nil)
	if err != nil {
		return nil, fmt.Errorf("[sispaa] cookie jar: %w", err)
	}
	return &http.Client{Jar: jar, Timeout: c.timeout}, nil
}

func (c *Client) render(ctx context.Context, hc *http.Client) (string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.base+"/sdmscasepool/SdmsCasePool/add.do", nil)
	if err != nil {
		return "", fmt.Errorf("[sispaa] could not form req to site: %w", err)
	}
	req.Header.Set("User-Agent", c.ua)
	req.Header.Set("Accept-Language", "en")
	res, err := hc.Do(req)
	if err != nil {
		return "", fmt.Errorf("[sispaa] trouble sending GET req: %w", err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return "", fmt.Errorf("[sispaa] render: status %d", res.StatusCode)
	}

	b, err := io.ReadAll(io.LimitReader(res.Body, 4<<20))
	if err != nil {
		return "", fmt.Errorf("[sispaa] could not read incoming data from site: %w", err)
	}
	return string(b), nil
}

func attr(n *html.Node, key string) string {
	for _, a := range n.Attr {
		if a.Key == key {
			return a.Val
		}
	}
	return ""
}

func hasAttr(n *html.Node, key string) bool {
	for _, a := range n.Attr {
		if a.Key == key {
			return true
		}
	}
	return false
}

func textContent(n *html.Node) string {
	var b strings.Builder
	var rec func(*html.Node)

	rec = func(m *html.Node) {
		if m.Type == html.TextNode {
			b.WriteString(m.Data)
		}
		for ch := m.FirstChild; ch != nil; ch = ch.NextSibling {
			rec(ch)
		}
	}
	rec(n)
	return strings.TrimSpace(b.String())
}

func ParseForm(doc string) (Form, error) {
	root, err := html.Parse(strings.NewReader(doc))
	if err != nil {
		return Form{}, fmt.Errorf("[sispaa] could not parse html: %w", err)
	}
	f := Form{Fields: map[string]string{}, Selects: map[string][]Option{}}
	var walk func(*html.Node)
	walk = func(n *html.Node) {
		if n.Type == html.ElementNode {
			switch n.Data {
			case "form":
				if attr(n, "name") == "sdmsCasePoolForm" {
					f.Action = attr(n, "action")
				}
			case "input":
				name := attr(n, "name")
				if name == "" {
					break
				}
				switch strings.ToLower(attr(n, "type")) {
				case "checkbox", "radio":
					if hasAttr(n, "checked") {
						f.Fields[name] = attr(n, "value")
					}
				case "submit", "button", "image", "file":
				default:
					f.Fields[name] = attr(n, "value")
				}
			case "textarea":
				if name := attr(n, "name"); name != "" {
					f.Fields[name] = textContent(n)
				}
			case "select":
				name := attr(n, "name")
				if name == "" {
					break
				}

				var opts []Option
				var collect func(*html.Node)
				collect = func(m *html.Node) {
					if m.Type == html.ElementNode && m.Data == "option" {
						val := attr(m, "value")
						if !hasAttr(m, "value") {
							val = textContent(m)
						}
						opts = append(opts, Option{Value: val, Label: textContent(m), Selected: hasAttr(m, "selected")})
					}
					for ch := m.FirstChild; ch != nil; ch = ch.NextSibling {
						collect(ch)
					}
				}
				collect(n)
				f.Selects[name] = opts
			}
		}
		for ch := n.FirstChild; ch != nil; ch = ch.NextSibling {
			walk(ch)
		}
	}
	walk(root)
	if f.Action == "" || f.Token() == "" {
		return Form{}, ErrShape
	}
	return f, nil
}

func ajaxDataLiterals(doc, marker string) ([]string, error) {
	i := strings.Index(doc, marker)
	if i < 0 {
		return nil, ErrShape
	}
	region := doc[i:]
	if len(region) > 600 {
		region = region[:600]
	}
	d := strings.Index(region, "data:")
	if d < 0 {
		return nil, ErrShape
	}
	expr := region[d+len("data:"):]
	if k := strings.Index(expr, ","); k >= 0 {
		expr = expr[:k]
	}
	var lits []string
	for _, piece := range strings.Split(expr, "+") {
		piece = strings.TrimSpace(piece)
		if len(piece) >= 2 && piece[0] == '\'' && piece[len(piece)-1] == '\'' {
			lits = append(lits, piece[1:len(piece)-1])
		}
	}
	if len(lits) == 0 {
		return nil, ErrShape
	}
	return lits, nil
}

func ParseOTPTemplate(doc string) (OTPTemplate, error) {
	var t OTPTemplate

	send, err := ajaxDataLiterals(doc, "ajaxsendOTP.do")
	if err != nil {
		return t, err
	}
	if len(send) != 3 {
		return t, ErrShape
	}
	t.EmailSlot = strings.TrimSuffix(send[0], "=")
	t.MobileSlot = strings.TrimSuffix(strings.TrimPrefix(send[1], "&"), "=")
	magic := strings.TrimPrefix(send[2], "&")
	eq := strings.Index(magic, "=")
	if eq < 0 {
		return t, ErrShape
	}
	t.MagicName, t.MagicValue = magic[:eq], magic[eq+1:]

	verify, err := ajaxDataLiterals(doc, "ajaxverifyOTP.do")
	if err != nil {
		return t, err
	}
	if len(verify) != 1 {
		return t, ErrShape
	}
	t.VerifyParam = strings.TrimSuffix(verify[0], "=")

	if t.EmailSlot == "" || t.MobileSlot == "" ||
		t.MagicName == "" || t.MagicValue == "" || t.VerifyParam == "" {
		return t, ErrShape
	}
	return t, nil
}

func (c *Client) ajax(ctx context.Context, hc *http.Client, path string, v url.Values) (string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.base+path, strings.NewReader(v.Encode()))
	if err != nil {
		return "", fmt.Errorf("[sispaa] build %s: %w", path, err)
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("User-Agent", c.ua)
	req.Header.Set("X-Requested-With", "XMLHttpRequest")
	req.Header.Set("Referer", c.base+"/sdmscasepool/SdmsCasePool/add.do")
	res, err := hc.Do(req)
	if err != nil {
		return "", fmt.Errorf("[sispaa] send POST req: %w", err)
	}
	defer res.Body.Close()
	b, err := io.ReadAll(io.LimitReader(res.Body, 1<<20))
	if err != nil {
		return "", fmt.Errorf("[sispaa] read %s: %w", path, err)
	}
	body := strings.TrimSpace(string(b))
	if body != "0" && body != "1" {
		return "", fmt.Errorf("[sispaa] %s: unexpected body (status %d): %.80q", path, res.StatusCode, body)
	}
	return body, nil
}

func (c *Client) sendOTP(ctx context.Context, hc *http.Client, t OTPTemplate, email, mobile string) error {
	v := url.Values{}
	// SISPAA's SMS gateway is unreliable, so OTP goes by email. The browser
	// sends only the selected channel; keep mobile as a fallback only when no
	// email is available.
	if email != "" {
		v.Set(t.EmailSlot, email)
		v.Set(t.MobileSlot, "")
	} else {
		v.Set(t.EmailSlot, "")
		v.Set(t.MobileSlot, mobile)
	}
	v.Set(t.MagicName, t.MagicValue)
	got, err := c.ajax(ctx, hc, "/sdmscasepool/SdmsCasePool/ajaxsendOTP.do", v)
	if err != nil {
		return err
	}
	if got != "1" {
		return ErrOTP
	}
	return nil
}

func (c *Client) verifyOTP(ctx context.Context, hc *http.Client, t OTPTemplate, code string) error {
	v := url.Values{}
	v.Set(t.VerifyParam, code)
	got, err := c.ajax(ctx, hc, "/sdmscasepool/SdmsCasePool/ajaxverifyOTP.do", v)
	if err != nil {
		return err
	}
	if got != "1" {
		return ErrOTP
	}
	return nil
}
