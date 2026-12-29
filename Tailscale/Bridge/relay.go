package main

import (
	"context"
	"io"
	"net"
	"strings"
	"sync"
	"time"
)

func forward(host string, port int) int {
	host = strings.ToLower(strings.TrimSuffix(host, "."))
	if port < 1 || port > 65535 || !validHost(host) {
		return 0
	}
	n := acquire()
	if n == nil {
		return 0
	}
	ln, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		n.users.Done()
		return 0
	}
	go func() {
		defer n.users.Done()
		relay(n.ctx, ln, func(ctx context.Context) (net.Conn, error) {
			return n.dial(ctx, host, uint16(port))
		})
	}()
	return ln.Addr().(*net.TCPAddr).Port
}

// Accept one NWConnection. Sill still performs TLS, certificate pinning and
// client authentication end-to-end. The relay only sees encrypted bytes.
func relay(ctx context.Context, ln *net.TCPListener, dial func(context.Context) (net.Conn, error)) {
	closeListener := context.AfterFunc(ctx, func() { ln.Close() })
	ln.SetDeadline(time.Now().Add(5 * time.Second))
	local, err := ln.AcceptTCP()
	ln.Close()
	closeListener()
	if err != nil {
		return
	}
	timeout, cancel := context.WithTimeout(ctx, 10*time.Second)
	remote, err := dial(timeout)
	cancel()
	if err != nil {
		local.Close()
		return
	}

	splice(ctx, local, remote)
}

func splice(ctx context.Context, local, remote net.Conn) {
	// Either peer closing ends the Sill session. Unblock both copy loops
	// before returning, so Stop can join all users before closing tsnet.
	shutdown := sync.OnceFunc(func() {
		local.Close()
		remote.Close()
	})
	defer context.AfterFunc(ctx, shutdown)()
	done := make(chan struct{})
	go func() {
		io.Copy(remote, local)
		shutdown()
		close(done)
	}()
	io.Copy(local, remote)
	shutdown()
	<-done
}
