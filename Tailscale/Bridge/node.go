package main

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"strings"
	"sync"
	"time"

	"tailscale.com/ipn/ipnstate"
	"tailscale.com/net/tsaddr"
	"tailscale.com/tsnet"
	"tailscale.com/util/dnsname"
)

type snapshot struct {
	State       string `json:"state"`
	AuthURL     string `json:"authURL,omitempty"`
	IP          string `json:"ip,omitempty"`
	Error       string `json:"error,omitempty"`
	IPv6        string `json:"ipv6,omitempty"`
	DNSName     string `json:"dnsName,omitempty"`
	ListenPort  int    `json:"listenPort,omitempty"`
	ListenError string `json:"listenError,omitempty"`
}

type node struct {
	server   *tsnet.Server
	ctx      context.Context
	cancel   context.CancelFunc
	ready    chan struct{} // closed once Start returns; also publishes startErr
	startErr error
	users    sync.WaitGroup
	incoming incoming
}

// Never hold this lock during startup, shutdown, a status query or a dial.
// The network queue must be able to request a port even during startup.
var active struct {
	sync.Mutex
	node     *node
	stopping bool
}

func start(dir string) bool {
	active.Lock()
	defer active.Unlock()
	if active.stopping {
		return false
	}
	if active.node != nil {
		return active.node.server.Dir == dir
	}
	ctx, cancel := context.WithCancel(context.Background())
	n := &node{
		server: &tsnet.Server{
			Dir: dir, Hostname: nodeHostname,
			// Interactive login URLs go only to the in-app login UI.
			UserLogf: func(string, ...any) {},
		},
		ctx: ctx, cancel: cancel, ready: make(chan struct{}),
	}
	active.node = n
	go func() {
		n.startErr = n.server.Start()
		close(n.ready)
	}()
	return true
}

func acquire() *node {
	active.Lock()
	defer active.Unlock()
	if active.node != nil {
		active.node.users.Add(1)
	}
	return active.node
}

func stop() {
	active.Lock()
	n := active.node
	if n == nil {
		active.Unlock()
		return
	}
	active.node, active.stopping = nil, true
	active.Unlock()

	n.cancel()
	<-n.ready
	n.users.Wait()
	n.incoming.close()
	n.server.Close()
	active.Lock()
	active.stopping = false
	active.Unlock()
}

func status() snapshot {
	n := acquire()
	if n == nil {
		return snapshot{State: "Stopped"}
	}
	defer n.users.Done()
	select {
	case <-n.ready:
	default:
		return snapshot{State: "Starting"}
	}
	lc, err := n.server.LocalClient()
	if err != nil {
		return snapshot{State: "Error", Error: "Could not start Tailscale."}
	}
	ctx, cancel := context.WithTimeout(n.ctx, 2*time.Second)
	defer cancel()
	st, err := lc.StatusWithoutPeers(ctx)
	if err != nil {
		return snapshot{State: "Error", Error: "Could not read Tailscale status."}
	}
	s := snapshot{State: st.BackendState}
	switch s.State {
	case "NeedsLogin":
		s.AuthURL = st.AuthURL
	case "Running":
		for _, ip := range st.TailscaleIPs {
			if s.IP == "" || ip.Is4() {
				s.IP = ip.String()
			}
			if ip.Is6() {
				s.IPv6 = ip.String()
			}
		}
		if st.Self != nil {
			s.DNSName = strings.TrimSuffix(st.Self.DNSName, ".")
		}
		n.incoming.describe(&s)
	case "NoState", "":
		s.State = "Starting"
	}
	return s
}

func validHost(host string) bool {
	if ip, err := netip.ParseAddr(host); err == nil {
		return ip.Zone() == "" && tsaddr.IsTailscaleIP(ip)
	}
	return strings.HasSuffix(host, ".ts.net") && !strings.HasPrefix(host, ".") && dnsname.ValidHostname(host) == nil
}

// Resolve both addresses and MagicDNS names exclusively from the authenticated
// peer map. Never send a name to the system resolver, or dial a non-peer.
func peerIP(st *ipnstate.Status, host string) (netip.Addr, bool) {
	want, _ := netip.ParseAddr(host)
	for _, peer := range st.Peer {
		if !want.IsValid() && !strings.EqualFold(strings.TrimSuffix(peer.DNSName, "."), host) {
			continue
		}
		for _, ip := range peer.TailscaleIPs {
			if tsaddr.IsTailscaleIP(ip) && (!want.IsValid() || want.Unmap() == ip) {
				return ip, true
			}
		}
	}
	return netip.Addr{}, false
}

func (n *node) dial(ctx context.Context, host string, port uint16) (net.Conn, error) {
	select {
	case <-n.ready:
		if n.startErr != nil {
			return nil, n.startErr
		}
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	lc, err := n.server.LocalClient()
	if err != nil {
		return nil, err
	}
	for {
		st, err := lc.Status(ctx)
		if err != nil {
			return nil, err
		}
		switch st.BackendState {
		case "Running":
			ip, ok := peerIP(st, host)
			if !ok {
				return nil, errors.New("no such Tailscale peer")
			}
			// This is the userspace branch of tsnet.Server.Dial. Call it
			// directly: Server.Dial can fall back to a host socket if a peer
			// disappears between lookup and dial. Recheck on tsnet upgrades.
			return n.server.Sys().Dialer.Get().NetstackDialTCP(ctx, netip.AddrPortFrom(ip, port))
		case "NoState", "Starting":
			select {
			case <-ctx.Done():
				return nil, ctx.Err()
			case <-time.After(200 * time.Millisecond):
			}
		default:
			return nil, errors.New("Tailscale is not connected")
		}
	}
}
