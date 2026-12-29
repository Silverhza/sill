//go:build darwin && !ios

package main

import "C"

import (
	"context"
	"net"
	"strconv"
	"sync"
	"sync/atomic"
	"time"
)

const nodeHostname = "sill-mac"

// A fresh pointer distinguishes an off/on transition even when the same
// port is reused. The UI owns the requested port across node restarts.
type gate struct{ port int }

var requested atomic.Pointer[gate]

// SillTSGate is called synchronously when the Remote Access listener changes.
// It must never wait for the lifecycle queue, network I/O, or relay shutdown.
//
//export SillTSGate
func SillTSGate(port C.int) {
	setGate(int(port))
}

func setGate(port int) {
	if port < 1024 || port > 65535 { // HostConfig.remotePort
		requested.Store(nil)
	} else if current := requested.Load(); current == nil || current.port != port {
		requested.Store(&gate{port: port})
	}
}

// SillTSListen takes the port reported ready by Sill's Remote Access listener.
// Call on the lifecycle queue after the local node reaches Running.
//
//export SillTSListen
func SillTSListen(port C.int) C.int {
	if listen(int(port)) {
		return 1
	}
	return 0
}

//export SillTSUnlisten
func SillTSUnlisten() {
	unlisten()
}

type incoming struct {
	mu       sync.Mutex
	grant    *gate
	problem  string
	listener net.Listener
	cancel   context.CancelFunc
	ended    chan struct{}
	users    sync.WaitGroup
}

func (i *incoming) running() bool {
	if i.listener == nil {
		return false
	}
	select {
	case <-i.ended:
		return false
	default:
		return true
	}
}

func (i *incoming) describe(s *snapshot) {
	i.mu.Lock()
	defer i.mu.Unlock()
	if i.running() {
		if i.grant == requested.Load() {
			s.ListenPort = i.grant.port
		}
	} else if i.listener != nil {
		s.ListenError = "Tailscale listener stopped."
	} else {
		s.ListenError = i.problem
	}
}

func listen(port int) bool {
	n := acquire()
	if n == nil {
		return false
	}
	defer n.users.Done()
	i := &n.incoming
	i.mu.Lock()
	defer i.mu.Unlock()
	grant := requested.Load()
	if grant == nil || grant.port != port {
		i.problem = "Remote Access is not listening on this port."
		return false
	}
	if i.running() && i.grant == grant {
		return true
	}
	// Do not keep the old forwarding destination if Sill changed its port.
	i.closeLocked()
	i.problem = "Tailscale is not connected."
	select {
	case <-n.ready:
		if n.startErr != nil || n.ctx.Err() != nil {
			return false
		}
	default:
		return false
	}
	v4, v6 := n.server.TailscaleIPs()
	if !v4.IsValid() && !v6.IsValid() {
		return false
	}

	// A wildcard tsnet listener only accepts traffic to this node's own
	// IPv4 and IPv6 addresses. There is no host TCP listener or Funnel.
	number := strconv.Itoa(port)
	ln, err := n.server.Listen("tcp", ":"+number)
	if err != nil {
		i.problem = "Could not open the Tailscale listener."
		return false
	}
	ctx, cancel := context.WithCancel(n.ctx)
	i.grant, i.problem = grant, ""
	i.listener, i.cancel, i.ended = ln, cancel, make(chan struct{})
	i.users.Go(func() {
		defer close(i.ended)
		defer cancel()
		for {
			peer, err := ln.Accept()
			if err != nil {
				return
			}
			// No peer-controlled destination. Sill handles the TLS handshake,
			// pairing and remote access policy at the other end of this relay.
			i.users.Go(func() {
				if requested.Load() != grant {
					peer.Close()
					return
				}
				d := net.Dialer{Timeout: 3 * time.Second}
				local, err := d.DialContext(ctx, "tcp4", "127.0.0.1:"+number)
				if err != nil {
					peer.Close()
					return
				}
				// A port can be revoked while the loopback dial is in flight.
				if requested.Load() != grant {
					local.Close()
					peer.Close()
					return
				}
				splice(ctx, local, peer)
			})
		}
	})
	return true
}

func unlisten() {
	n := acquire()
	if n == nil {
		return
	}
	defer n.users.Done()
	n.incoming.close()
}

func (i *incoming) close() {
	i.mu.Lock()
	defer i.mu.Unlock()
	i.closeLocked()
}

func (i *incoming) closeLocked() {
	if i.listener != nil {
		i.cancel()
		i.listener.Close()
		i.users.Wait()
		i.listener = nil
	}
	i.grant, i.problem = nil, ""
}
