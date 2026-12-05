package sispaa

import (
	"context"
	"errors"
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

// Success page must yield a ticket. Red until ticketRE is pinned on form #1:
// the current placeholder is a JS-style literal with no capture group.
func TestClassifySuccess(t *testing.T) {
	if ticketRE.NumSubexp() < 1 {
		t.Fatal("ticketRE has no capture group; pin it on the first real success page")
	}
	tk, err := readTicket(`<html><body>Thank you. ID Tiket: ABC123456</body></html>`)
	if err != nil {
		t.Fatal(err)
	}
	if tk.ID == "" {
		t.Fatal("empty ticket id")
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
