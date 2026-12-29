//go:build darwin && !ios && sill_derp

// This file is staged alongside the original DERP client only for Sill on Mac.
package derphttp

import (
	"context"
	"net"
	"net/netip"
	"net/url"
	"strconv"
	"strings"
	"sync/atomic"
	"time"

	"tailscale.com/derp"
	"tailscale.com/util/dnsname"
)

type sillProxyConfig struct {
	endpoint url.URL
	last     atomic.Int32
}

const (
	sillProxied  = 1
	sillFallback = 2
)

// Sill runs a single embedded node. A new configuration gets its own status,
// so a late result from a stopped node cannot overwrite the new node's state.
var sillProxy atomic.Pointer[sillProxyConfig]

// SillSetDERPProxy installs a host and a separate port before starting tsnet.
// A zero port restores the stock client.
func SillSetDERPProxy(host string, port int) bool {
	if port == 0 {
		sillProxy.Store(nil)
		return true
	}
	if port < 1 || port > 65535 || host == "" {
		return false
	}
	if addr, err := netip.ParseAddr(host); err == nil {
		if addr.Zone() != "" {
			return false
		}
		host = addr.String()
	} else if dnsname.ValidHostname(host) != nil || strings.Trim(host, ".0123456789") == "" || strings.HasPrefix(host, ".") {
		return false
	}
	endpoint := url.URL{Scheme: "http", Host: net.JoinHostPort(host, strconv.Itoa(port))}
	sillProxy.Store(&sillProxyConfig{endpoint: endpoint})
	return true
}

// SillDERPStatus describes the last relay attempt. A DERP connection may
// remain open while actual packets to a peer are taking the direct UDP path.
func SillDERPStatus() string {
	cfg := sillProxy.Load()
	if cfg == nil {
		return "disabled"
	}
	switch cfg.last.Load() {
	case sillProxied:
		return "proxy"
	case sillFallback:
		return "fallback"
	default:
		return "waiting"
	}
}

type sillRouteKey struct{}
type sillRoute struct{ proxy *url.URL } // nil forces direct, bypassing the environment proxy

// connectLocked keeps the upstream handshake, TLS checks and node selection
// intact. Only region connections made by the Mac relay client opt in.
func (c *Client) connectLocked(ctx context.Context, caller string, upgrade WebsocketUpgrader) (*derp.Client, int, error) {
	cfg := sillProxy.Load()
	if cfg == nil || c.getRegion == nil {
		return c.sillConnectOnce(ctx, caller, upgrade)
	}

	// TLS fast-start can report success just before a bad tunnel drops.
	// For a rapid reconnect of that client, try one direct dial first.
	earlyDrop := time.Since(c.sillProxyStarted) < 5*time.Second
	c.sillProxyStarted = time.Time{}
	if !earlyDrop {
		routed := context.WithValue(ctx, sillRouteKey{}, sillRoute{proxy: &cfg.endpoint})
		// Bound the entire proxy attempt, including a stalled CONNECT or TLS.
		attempt, cancel := context.WithTimeout(routed, 3*time.Second)
		client, gen, err := c.sillConnectOnce(attempt, caller, upgrade)
		cancel()
		if err == nil {
			c.sillProxyStarted = time.Now()
			cfg.last.Store(sillProxied)
			return client, gen, nil
		}
		if ctx.Err() != nil || c.ctx.Err() != nil {
			return nil, 0, err
		}
	}
	cfg.last.Store(sillFallback)
	return c.sillConnectOnce(context.WithValue(ctx, sillRouteKey{}, sillRoute{}), caller, upgrade)
}
