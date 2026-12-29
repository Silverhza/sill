// Package main builds as a C archive for Sill on iOS or macOS.
package main

import "C"

import (
	"encoding/json"
	"path/filepath"
)

func main() {}

//export SillTSStart
func SillTSStart(dir *C.char) C.int {
	path := C.GoString(dir)
	if !filepath.IsAbs(path) || !start(path) {
		return 0
	}
	return 1
}

// SillTSStatus returns a copy owned by the caller. Swift releases it with free.
//
//export SillTSStatus
func SillTSStatus() *C.char {
	data, _ := json.Marshal(status())
	return C.CString(string(data))
}

//export SillTSStop
func SillTSStop() {
	stop()
}

//export SillTSForward
func SillTSForward(host *C.char, port C.int) C.int {
	return C.int(forward(C.GoString(host), int(port)))
}
