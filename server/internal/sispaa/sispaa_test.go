package sispaa

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"
)

func fixture(t *testing.T) string {
	t.Helper()
	b, err := os.ReadFile("testdata/render_a.html")
	if err != nil {
		t.Fatalf("read fixture: %v", err)
	}
	return string(b)
}

// The rendered form must round-trip: every hidden field the server sent comes
// back, plus the Struts token and the save action.
func TestParseFormRoundTrip(t *testing.T) {
	f, err := ParseForm(fixture(t))
	if err != nil {
		t.Fatal(err)
	}
	if f.Token() == "" {
		t.Fatal("struts token missing")
	}
	if !strings.Contains(f.Action, "SdmsCasePool/save.do") {
		t.Fatalf("action = %q", f.Action)
	}
	for _, k := range []string{
		"cpTarget", "cpTargetHost", "cpTargetOri", "cpSource", "cpLatLng",
		"cpCategory", "cpCategoryDisp", "cpTargetDisp", "OTPhidden", "OTPUserHidden",
	} {
		if _, ok := f.Fields[k]; !ok {
			t.Errorf("hidden field %s missing from round-trip", k)
		}
	}
	if got := f.Selected("cpTarget1"); got != "44261:N" {
		t.Errorf("cpTarget1 selected = %q, want 44261:N", got)
	}
}

// OTP slots and the magic name=value are parsed from the inline JS, and a
// different render yields a different template (per-session obfuscation).
func TestParseOTPTemplatePerSession(t *testing.T) {
	doc := fixture(t)
	a, err := ParseOTPTemplate(doc)
	if err != nil {
		t.Fatal(err)
	}
	if a.EmailSlot == "" || a.MobileSlot == "" || a.MagicName == "" || a.MagicValue == "" || a.VerifyParam == "" {
		t.Fatalf("incomplete template: %+v", a)
	}
	mutated := strings.Replace(doc, a.MagicName+"="+a.MagicValue, "9999999=8888888", 1)
	b, err := ParseOTPTemplate(mutated)
	if err != nil {
		t.Fatal(err)
	}
	if b.MagicName != "9999999" || b.MagicValue != "8888888" {
		t.Fatalf("mutated magic not parsed: %+v", b)
	}
	if a.MagicName == b.MagicName && a.MagicValue == b.MagicValue {
		t.Fatal("expected per-session magic to differ")
	}
}

func TestAjaxDataLiteralsShape(t *testing.T) {
	if _, err := ajaxDataLiterals("<html>no ajax here</html>", "ajaxsendOTP.do"); !errors.Is(err, ErrShape) {
		t.Fatalf("want ErrShape, got %v", err)
	}
}

// A save.do that re-renders the form is a validation/token failure, not success.
func TestClassifyRerender(t *testing.T) {
	if _, err := readTicket(fixture(t)); !errors.Is(err, ErrValidation) {
		t.Fatalf("want ErrValidation, got %v", err)
	}
}

// Success page must yield a ticket. The live page uses
// "PCB.371149 is your feedback reference ID" and a ticket.do?cpId= link.
func TestClassifySuccess(t *testing.T) {
	cases := []struct{ body, want string }{
		{`<html><body>Thank you. ID Tiket: ABC123456</body></html>`, "ABC123456"},
		{`<html><body>Tiket Id adalah 41372.084359</body></html>`, "41372.084359"},
		{`<html><body>No. Rujukan: 41372.084359.</body></html>`, "41372.084359"},
		// Live email format.
		{`ID Tiket                       : PCB.371146`, "PCB.371146"},
		// Live success page: sentence with the value before the label.
		{`<p>Thank you. Your feedback is successfully submited. <strong>PCB.371149 </strong>is your feedback reference ID.</p>`, "PCB.371149"},
		// Live success page: the authoritative print link.
		{"var url = \"/eApps/sdmscasepool/SdmsCasePool/ticket.do?cpId=\" \n + \"PCB.371149\" + \"&rqDocTyp=\"", "PCB.371149"},
		// Live success page: label, colon and value in separate table cells.
		{`<table><tr><td>ID Tiket</td><td>:</td><td>PCB.371146</td></tr></table>`, "PCB.371146"},
		{`<table><tr><td>ID&nbsp;Tiket</td><td>:</td><td>PCB.371146</td></tr></table>`, "PCB.371146"},
	}
	for _, tc := range cases {
		tk, err := readTicket(tc.body)
		if err != nil {
			t.Fatalf("readTicket(%q): %v", tc.body, err)
		}
		if tk.ID != tc.want {
			t.Errorf("ticket = %q, want %q", tk.ID, tc.want)
		}
	}
}

// Live negative run, zero tickets / zero real SMS. Opt in:
//
//	SISPAA_LIVE=1 go test ./internal/sispaa -run Live -v
func TestLiveNegative(t *testing.T) {
	if os.Getenv("SISPAA_LIVE") != "1" {
		t.Skip("set SISPAA_LIVE=1 to run against pcb.spab.gov.my")
	}
	c := New("https://pcb.spab.gov.my/eApps")
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()

	s, err := c.Begin(ctx, Submission{
		Email:  "nobody@example.invalid",
		Mobile: "0000000000",
	})
	if err != nil {
		t.Fatalf("Begin (bogus contacts): %v", err)
	}
	if _, err := c.Finish(ctx, s, "000000"); !errors.Is(err, ErrOTP) {
		t.Fatalf("Finish(wrong code) want ErrOTP, got %v", err)
	}
}

// OTP goes by email (SISPAA's SMS channel is unreliable). The browser sends
// only the selected channel; the other slot is empty. Mobile remains a fallback
// only when no email is available.
func TestSendOTPChannelShape(t *testing.T) {
	tpl := OTPTemplate{
		EmailSlot:  "emailSlot",
		MobileSlot: "mobileSlot",
		MagicName:  "magic",
		MagicValue: "value",
	}

	cases := []struct {
		name          string
		email, mobile string
		wantEmail     string
		wantMobile    string
	}{
		{
			name:       "email present wins and leaves mobile slot empty",
			email:      "a@example.com",
			mobile:     "0123429663",
			wantEmail:  "a@example.com",
			wantMobile: "",
		},
		{
			name:       "no email falls back to mobile",
			email:      "",
			mobile:     "0123429663",
			wantEmail:  "",
			wantMobile: "0123429663",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			var got string
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				b, _ := io.ReadAll(r.Body)
				got = string(b)
				w.Write([]byte("1"))
			}))
			defer srv.Close()

			c := New(srv.URL)
			if err := c.sendOTP(context.Background(), srv.Client(), tpl, tc.email, tc.mobile); err != nil {
				t.Fatalf("sendOTP: %v", err)
			}
			values, err := url.ParseQuery(got)
			if err != nil {
				t.Fatalf("parse form: %v", err)
			}
			if values.Get(tpl.EmailSlot) != tc.wantEmail {
				t.Errorf("email slot = %q, want %q", values.Get(tpl.EmailSlot), tc.wantEmail)
			}
			if values.Get(tpl.MobileSlot) != tc.wantMobile {
				t.Errorf("mobile slot = %q, want %q", values.Get(tpl.MobileSlot), tc.wantMobile)
			}
			if values.Get(tpl.MagicName) != tpl.MagicValue {
				t.Errorf("magic = %q, want %q", values.Get(tpl.MagicName), tpl.MagicValue)
			}
		})
	}
}
