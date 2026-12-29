//go:build darwin && !ios && sill_derp

package main

import "C"
import "tailscale.com/derp/derphttp"

//export SillTSSetDERPProxy
func SillTSSetDERPProxy(host *C.char, port C.int) C.int {
	if derphttp.SillSetDERPProxy(C.GoString(host), int(port)) {
		return 1
	}
	return 0
}

//export SillTSDERPStatus
func SillTSDERPStatus() *C.char {
	return C.CString(derphttp.SillDERPStatus())
}
