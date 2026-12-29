package main

import (
	"context"
	"io"
	"net"
	"net/http/httptest"
	"net/netip"
	"strings"
	"testing"
	"time"

	"tailscale.com/envknob"
	"tailscale.com/ipn/ipnstate"
	"tailscale.com/net/netns"
	"tailscale.com/tsnet"
	"tailscale.com/tstest/integration"
	"tailscale.com/tstest/integration/testcontrol"
	"tailscale.com/types/logger"
)

func TestTargets(t *testing.T) {
	for _, host := range []string{"", "ts.net", ".ts.net", "mac", "127.0.0.1", "localhost", "::1", "192.168.1.2", "100.128.0.1", "100.63.0.1", "fd7a:115c:a1e1::1", "a.ts.net.invalid", "a@b.ts.net", "https://foo.ts.net"} {
		if validHost(host) {
			t.Errorf("accepted %q", host)
		}
	}
	for _, host := range []string{"100.64.0.1", "100.127.255.254", "fd7a:115c:a1e0::1", "mac.lab.ts.net"} {
		if !validHost(host) {
			t.Errorf("rejected %q", host)
		}
	}
	if _, ok := peerIP(&ipnstate.Status{}, "100.64.0.1"); ok {
		t.Fatal("unknown peer accepted")
	}
}

func waitFor(t *testing.T, label string, ready func() bool) {
	ctx, cancel := context.WithTimeout(t.Context(), 30*time.Second)
	defer cancel()
	t.Helper()
	for !ready() {
		select {
		case <-time.After(30 * time.Millisecond):
		case <-ctx.Done():
			t.Fatalf("waiting for %s: %v", label, ctx.Err())
		}
	}
}

// The control server, DERP and STUN all run on loopback. No production account,
// credential or installed Tailscale client is used by this test.
func testNodes(t *testing.T) (*tsnet.Server, []netip.Addr, string, *testcontrol.Server) {
	t.Helper()
	return testNodesWithSetup(t, nil)
}

func testNodesWithSetup(t *testing.T, beforeStart func(*testcontrol.Server)) (*tsnet.Server, []netip.Addr, string, *testcontrol.Server) {
	t.Helper()
	netns.SetEnabled(false)
	t.Cleanup(func() { netns.SetEnabled(true) })
	envknob.SetenvForTest(t, "TS_DISABLE_PORTMAPPER", "1")
	for _, name := range []string{"TS_AUTHKEY", "TS_AUTH_KEY", "TS_CLIENT_SECRET", "TS_CLIENT_ID", "TS_ID_TOKEN", "TS_AUDIENCE", "TSNET_FORCE_LOGIN"} {
		t.Setenv(name, "")
	}
	control := &testcontrol.Server{
		DERPMap:     integration.RunDERPAndSTUN(t, logger.Discard, "127.0.0.1"),
		RequireAuth: true, MagicDNSDomain: "lab.ts.net", Logf: logger.Discard,
	}
	if beforeStart != nil {
		beforeStart(control)
	}
	control.HTTPTestServer = httptest.NewServer(control)
	t.Cleanup(control.HTTPTestServer.Close)
	t.Setenv("TS_CONTROL_URL", control.BaseURL())
	ctx, cancel := context.WithTimeout(t.Context(), 30*time.Second)
	defer cancel()

	mac := &tsnet.Server{Dir: t.TempDir(), Hostname: "mac", UserLogf: logger.Discard}
	lc, err := mac.LocalClient()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { mac.Close() })
	var macIPs []netip.Addr
	waitFor(t, "Mac login", func() bool {
		st, err := lc.Status(ctx)
		if err != nil {
			t.Fatal(err)
		}
		if st.AuthURL != "" {
			control.CompleteAuth(st.AuthURL)
		}
		macIPs = st.TailscaleIPs
		return st.BackendState == "Running" && len(macIPs) == 2
	})
	dir := t.TempDir()
	if !start(dir) || !start(dir) {
		t.Fatal("node should start once")
	}
	t.Cleanup(stop)
	waitFor(t, "Sill browser login URL", func() bool {
		s := status()
		return s.State == "NeedsLogin" && strings.HasPrefix(s.AuthURL, control.BaseURL()+"/") && control.CompleteAuth(s.AuthURL)
	})
	waitFor(t, "Sill running", func() bool { return status().State == "Running" })
	return mac, macIPs, dir, control
}

func TestTailnet(t *testing.T) {
	mac, macIPs, dir, control := testNodes(t)
	ln, err := mac.Listen("tcp", ":7654")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go func() { defer c.Close(); io.Copy(c, c) }()
		}
	}()

	ip := status().IP
	if ip == "" {
		t.Fatal("missing Tailscale IP")
	}

	echo := func(host string) net.Conn {
		t.Helper()
		port := forward(host, 7654)
		if port == 0 {
			t.Fatalf("no listener for %s", host)
		}
		addr := &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1), Port: port}
		c, err := net.DialTimeout("tcp4", addr.String(), time.Second)
		if err != nil {
			t.Fatal(err)
		}
		c.SetDeadline(time.Now().Add(12 * time.Second))
		payload := "Sill stream\x00\x01"
		if _, err := io.WriteString(c, payload); err != nil {
			t.Fatal(err)
		}
		b := make([]byte, len(payload))
		if _, err := io.ReadFull(c, b); err != nil || string(b) != payload {
			t.Fatalf("echo via %s: %q %v", host, b, err)
		}
		if extra, err := net.DialTimeout("tcp4", addr.String(), time.Second); err == nil {
			extra.Close()
			t.Fatal("listener accepted a second client")
		}
		return c
	}
	for _, host := range []string{macIPs[0].String(), macIPs[1].String(), "MAC.LAB.TS.NET."} {
		echo(host).Close()
	}
	open := echo("mac.lab.ts.net")
	defer open.Close()
	if forward("mac.lab.ts.net", 7654) == 0 {
		t.Fatal("no pending listener")
	}
	stop()
	open.SetReadDeadline(time.Now().Add(time.Second))
	if _, err := open.Read(make([]byte, 1)); err != io.EOF {
		t.Fatalf("stop did not end relay: %v", err)
	}
	if status().State != "Stopped" || forward("mac.lab.ts.net", 7654) != 0 {
		t.Fatal("node still active")
	}
	if !start(dir) {
		t.Fatal("restart failed")
	}
	waitFor(t, "Sill restart", func() bool { return status().State == "Running" })
	if status().IP != ip || control.NumNodes() != 2 {
		t.Fatal("restart changed identity")
	}
	echo("mac.lab.ts.net").Close()
}
