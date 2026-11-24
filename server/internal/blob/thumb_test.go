package blob

import (
	"bytes"
	"encoding/binary"
	"image"
	"image/jpeg"
	"image/png"
	"testing"
)

// jpegWithOrientation slips an APP1/EXIF segment in right after SOI, carrying
// the given Orientation tag (1 = normal, 6 = rotate 90° clockwise). Phones
// store the sensor frame and flag it this way, so every upload from one needs
// the tag honoured or the preview comes back sideways.
func jpegWithOrientation(t *testing.T, jpg []byte, orientation uint16) []byte {
	t.Helper()

	if len(jpg) < 2 || jpg[0] != 0xFF || jpg[1] != 0xD8 {
		t.Fatal("not a jpeg")
	}

	tiff := []byte{
		'I', 'I', 0x2A, 0x00, // little-endian, magic 42
		0x08, 0x00, 0x00, 0x00, // IFD0 starts at offset 8
		0x01, 0x00, // one entry
		0x12, 0x01, // tag 0x0112 = Orientation
		0x03, 0x00, // type SHORT
		0x01, 0x00, 0x00, 0x00, // count 1
		byte(orientation), 0x00, 0x00, 0x00,
		0x00, 0x00, 0x00, 0x00, // no next IFD
	}

	payload := append([]byte("Exif\x00\x00"), tiff...)
	seg := make([]byte, 4)
	seg[0], seg[1] = 0xFF, 0xE1
	binary.BigEndian.PutUint16(seg[2:], uint16(len(payload)+2))

	out := make([]byte, 0, len(jpg)+len(seg)+len(payload))
	out = append(out, jpg[:2]...)
	out = append(out, seg...)
	out = append(out, payload...)
	out = append(out, jpg[2:]...)
	return out
}

func TestResizeAppliesEXIFOrientation(t *testing.T) {
	src := image.NewRGBA(image.Rect(0, 0, 200, 100))
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, src, nil); err != nil {
		t.Fatal(err)
	}

	// Control: the untagged frame is 200x100, so a pass below can't be luck.
	plain, err := Resize(buf.Bytes(), 1024, 80)
	if err != nil {
		t.Fatal(err)
	}
	if c, _, _ := image.DecodeConfig(bytes.NewReader(plain)); c.Width != 200 || c.Height != 100 {
		t.Fatalf("untagged = %dx%d, want 200x100", c.Width, c.Height)
	}

	tagged, err := Resize(jpegWithOrientation(t, buf.Bytes(), 6), 1024, 80)
	if err != nil {
		t.Fatal(err)
	}
	c, format, err := image.DecodeConfig(bytes.NewReader(tagged))
	if err != nil {
		t.Fatal(err)
	}
	if format != "jpeg" {
		t.Errorf("format = %q, want jpeg", format)
	}
	if c.Width != 100 || c.Height != 200 {
		t.Fatalf("orientation 6 = %dx%d, want 100x200 (rotated)", c.Width, c.Height)
	}
}

// Preview and full-size copies come from the same bytes; both widths must
// hold their aspect ratio, since a squashed thumbnail looks like a bad photo.
func TestResizeBothSizesKeepAspect(t *testing.T) {
	src := image.NewRGBA(image.Rect(0, 0, 3000, 1000))
	var buf bytes.Buffer
	if err := png.Encode(&buf, src); err != nil {
		t.Fatal(err)
	}

	cases := []struct {
		name  string
		maxW  int
		wantW int
		wantH int
	}{
		{"full", 1024, 1024, 341},
		{"thumb", 256, 256, 85},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			out, err := Resize(buf.Bytes(), tc.maxW, 80)
			if err != nil {
				t.Fatal(err)
			}
			c, _, err := image.DecodeConfig(bytes.NewReader(out))
			if err != nil {
				t.Fatal(err)
			}
			if c.Width != tc.wantW || c.Height != tc.wantH {
				t.Errorf("got %dx%d, want %dx%d", c.Width, c.Height, tc.wantW, tc.wantH)
			}
		})
	}
}

// A portrait photo is taller than the cap is wide: the cap applies to width
// only, and the height must grow, not clamp.
func TestResizePortraitKeepsHeight(t *testing.T) {
	src := image.NewRGBA(image.Rect(0, 0, 500, 2000))
	var buf bytes.Buffer
	if err := png.Encode(&buf, src); err != nil {
		t.Fatal(err)
	}

	out, err := Resize(buf.Bytes(), 250, 80)
	if err != nil {
		t.Fatal(err)
	}
	c, _, err := image.DecodeConfig(bytes.NewReader(out))
	if err != nil {
		t.Fatal(err)
	}
	if c.Width != 250 || c.Height != 1000 {
		t.Errorf("got %dx%d, want 250x1000", c.Width, c.Height)
	}
}

// A one-pixel upload must not divide by zero on the way through.
func TestResizeTinyImage(t *testing.T) {
	src := image.NewRGBA(image.Rect(0, 0, 1, 1))
	var buf bytes.Buffer
	if err := png.Encode(&buf, src); err != nil {
		t.Fatal(err)
	}

	out, err := Resize(buf.Bytes(), 1024, 80)
	if err != nil {
		t.Fatalf("1x1 image: %v", err)
	}
	c, _, err := image.DecodeConfig(bytes.NewReader(out))
	if err != nil {
		t.Fatal(err)
	}
	if c.Width != 1 || c.Height != 1 {
		t.Errorf("got %dx%d, want 1x1", c.Width, c.Height)
	}
}
