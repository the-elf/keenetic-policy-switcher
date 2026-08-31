// Package web embeds the static frontend (index.html, app.js, style.css)
// into the binary so the app is a single self-contained executable.
package web

import (
	"embed"
	"io/fs"
)

//go:embed frontend/index.html frontend/app.js frontend/style.css
var rawFS embed.FS

// FS serves the embedded frontend files rooted at "/" (i.e. "index.html",
// not "frontend/index.html"), matching the on-disk frontend/ layout used
// only for organizing the embed source.
var FS = mustSub(rawFS, "frontend")

func mustSub(f embed.FS, dir string) fs.FS {
	sub, err := fs.Sub(f, dir)
	if err != nil {
		panic(err)
	}
	return sub
}
