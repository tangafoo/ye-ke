package blob

import (
	"bytes"
	"fmt"
	"image"
	"image/jpeg"

	"github.com/disintegration/imaging"
	"golang.org/x/image/draw"
	_ "golang.org/x/image/webp"
)

// Thumbnail decodes a JPEG/PNG/GIF/WebP, scales it down to at most maxW
// pixels wide (never up), and re-encodes it as JPEG. News photos are stored
// this way: a small credited thumbnail, not the outlet's full image.
func Resize(src []byte, maxW, quality int) ([]byte, error) {
	img, err := imaging.Decode(bytes.NewReader(src), imaging.AutoOrientation(true))
	if err != nil {
		return nil, fmt.Errorf("[blob] decode: %w", err)
	}

	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	if w == 0 || h == 0 {
		return nil, fmt.Errorf("[blob] empty image")
	}
	if w > maxW {
		h = h * maxW / w
		w = maxW
	}

	dst := image.NewRGBA(image.Rect(0, 0, w, h))
	draw.CatmullRom.Scale(dst, dst.Bounds(), img, b, draw.Over, nil)

	var out bytes.Buffer
	if err := jpeg.Encode(&out, dst, &jpeg.Options{Quality: quality}); err != nil {
		return nil, fmt.Errorf("[blob] encode: %w", err)
	}
	return out.Bytes(), nil
}
