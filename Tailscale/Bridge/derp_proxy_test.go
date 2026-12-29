//go:build darwin && !ios && sill_derp

package main

import (
	"context"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strconv"
	"sync/atomic"
	"testing"
	"time"

	"tailscale.com/derp"
	"tailscale.com/derp/derphttp"
	"tailscale.com/net/netmon"
	"tailscale.com/tailcfg"
	"tailscale.com/tstest/integration"
	"tailscale.com/tstest/integration/testcontrol"
	"tailscale.com/types/key"
	"tailscale.com/types/logger"
)

func TestSillDERPValidation(t *testing.T) {
	defer derphttp.SillSetDERPProxy("", 0)
	for _, host := range []string{"", "http://127.0.0.1", "user@localhost", "127.0.0.1:8080", "localhost\r\nX: bad"} {
		if derphttp.SillSetDERPProxy(host, 8080) {
			t.Errorf("accepted invalid host %q", host)
		}
	}
	for _, port := range []int{-1, 65536} {
		if derphttp.SillSetDERPProxy("127.0.0.1", port) {
			t.Errorf("accepted invalid port %d", port)
		}
	}
}

// Only the test DERP server is reachable through this CONNECT handler.
func derpTestProxy(t *testing.T, target, mode string, requests *atomic.Int32, drop <-chan struct{}) int {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		if r.Method != http.MethodConnect || r.Host != target || r.RequestURI != target {
			t.Errorf("unexpected proxy request %s %q (Host %q)", r.Method, r.RequestURI, r.Host)
			w.WriteHeader(http.StatusForbidden)
			return
		}
		if mode == "407" {
			w.WriteHeader(http.StatusProxyAuthRequired)
			return
		}
		client, _, err := w.(http.Hijacker).Hijack()
		if err != nil {
			t.Error(err)
			return
		}
		defer client.Close()
		client.SetDeadline(time.Now().Add(10 * time.Second))
		io.WriteString(client, "HTTP/1.1 200 Connection Established\r\n\r\n")
		switch mode {
		case "stall":
			io.Copy(io.Discard, client)
		case "badTLS":
			io.WriteString(client, "not a TLS record")
		default:
			upstream, err := net.DialTimeout("tcp4", target, time.Second)
			if err != nil {
				t.Error(err)
				return
			}
			ctx := t.Context()
			if drop != nil {
				go func() {
					select {
					case <-drop:
						client.Close()
					case <-ctx.Done():
					}
				}()
			}
			splice(ctx, client, upstream)
		}
	}))
	t.Cleanup(server.Close)
	port := server.Listener.Addr().(*net.TCPAddr).Port
	if mode == "unavailable" {
		server.Close()
	}
	return port
}

// Keep both DERP connections open while the two local nodes discover and
// use their direct path. A proxied relay must not force peer traffic over it.
func TestSillDERPDirectUDP(t *testing.T) {
	var requests atomic.Int32
	peer, _, _, _ := testNodesWithSetup(t, func(control *testcontrol.Server) {
		target := net.JoinHostPort("127.0.0.1", strconv.Itoa(control.DERPMap.Regions[1].Nodes[0].DERPPort))
		port := derpTestProxy(t, target, "success", &requests, nil)
		if !derphttp.SillSetDERPProxy("127.0.0.1", port) {
			t.Fatal("could not configure test proxy")
		}
		t.Cleanup(func() { derphttp.SillSetDERPProxy("", 0) })
	})
	waitFor(t, "proxied relays", func() bool {
		return requests.Load() >= 2 && derphttp.SillDERPStatus() == "proxy"
	})
	lc, err := peer.LocalClient()
	if err != nil {
		t.Fatal(err)
	}
	ip := netip.MustParseAddr(status().IP)
	waitFor(t, "direct UDP", func() bool {
		ctx, cancel := context.WithTimeout(t.Context(), 1500*time.Millisecond)
		defer cancel()
		ping, err := lc.Ping(ctx, ip, tailcfg.PingDisco)
		return err == nil && ping.Endpoint != "" && ping.DERPRegionID == 0 && ping.PeerRelay == ""
	})
}

func TestSillDERPTransport(t *testing.T) {
	const host = "127.0.0.1"
	region := integration.RunDERPAndSTUN(t, logger.Discard, host).Regions[1]
	target := net.JoinHostPort(host, strconv.Itoa(region.Nodes[0].DERPPort))
	for _, mode := range []string{"disabled", "success", "407", "unavailable", "badTLS", "stall", "earlyDrop"} {
		t.Run(mode, func(t *testing.T) {
			var requests atomic.Int32
			var drop chan struct{}
			if mode == "earlyDrop" {
				drop = make(chan struct{})
			}
			port := derpTestProxy(t, target, mode, &requests, drop)
			if mode == "disabled" {
				port = 0
			}
			defer derphttp.SillSetDERPProxy("", 0)
			if !derphttp.SillSetDERPProxy(host, port) {
				t.Fatal("could not configure local proxy")
			}
			checkStatus := func(want string) {
				t.Helper()
				if got := derphttp.SillDERPStatus(); got != want {
					t.Fatalf("DERP status %q, want %q", got, want)
				}
			}
			ctx, cancel := context.WithTimeout(t.Context(), 7*time.Second)
			defer cancel()
			mon := netmon.NewStatic()
			defer mon.Close()
			if port != 0 {
				checkStatus("waiting")
				probe := derphttp.NewNetcheckClient(logger.Discard, mon)
				defer probe.Close()
				_, conn, _, err := probe.DialRegionTLS(ctx, region)
				if err != nil {
					t.Fatal(err)
				}
				conn.Close()
				if requests.Load() != 0 {
					t.Fatal("netcheck went through the proxy")
				}
				checkStatus("waiting")
			} else {
				checkStatus("disabled")
			}
			connect := func() {
				t.Helper()
				c := derphttp.NewRegionClient(key.NewNode(), logger.Discard, mon, func() *tailcfg.DERPRegion { return region })
				defer c.Close()
				stop := context.AfterFunc(ctx, func() { c.Close() })
				defer stop()
				handshake := func() {
					t.Helper()
					if err := c.Connect(ctx); err != nil {
						t.Fatal(err)
					}
					msg, err := c.Recv()
					if _, ok := msg.(derp.ServerInfoMessage); err != nil || !ok {
						t.Fatalf("expected DERP server info, got %T, %v", msg, err)
					}
				}
				handshake()
				if drop != nil {
					checkStatus("proxy")
					close(drop)
					if _, err := c.Recv(); err == nil {
						t.Fatal("expected proxy disconnect")
					}
					handshake()
				}
			}
			connect()
			wantRequests := int32(1)
			switch mode {
			case "disabled":
				checkStatus("disabled")
				wantRequests = 0
			case "success":
				checkStatus("proxy")
			case "unavailable":
				checkStatus("fallback")
				wantRequests = 0
			default:
				checkStatus("fallback")
			}
			if got := requests.Load(); got != wantRequests {
				t.Fatalf("got %d CONNECT requests, want %d", got, wantRequests)
			}
			if mode == "407" {
				// Reconfiguring to a working proxy must clear any cooldown.
				var recovered atomic.Int32
				next := derpTestProxy(t, target, "success", &recovered, nil)
				if !derphttp.SillSetDERPProxy(host, next) {
					t.Fatal("could not switch proxies")
				}
				checkStatus("waiting")
				connect()
				checkStatus("proxy")
				if recovered.Load() != 1 {
					t.Fatal("did not recover via the new proxy")
				}
			}
		})
	}
}
