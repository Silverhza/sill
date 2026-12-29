//go:build darwin && !ios

package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"io"
	"net"
	"net/http/httptest"
	"net/netip"
	"sync/atomic"
	"testing"
	"time"
)

// A local TLS echo server stands in for Sill's Remote Access listener.
func loopbackPort(t *testing.T, cert tls.Certificate, sessions *atomic.Int32) int {
	t.Helper()
	ln, err := tls.Listen("tcp4", "127.0.0.1:0", &tls.Config{
		Certificates: []tls.Certificate{cert},
		MinVersion:   tls.VersionTLS13,
		NextProtos:   []string{"sill/1"},
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ln.Close() })
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			sessions.Add(1)
			go func() {
				defer sessions.Add(-1)
				defer c.Close()
				io.Copy(c, c)
			}()
		}
	}()
	return ln.Addr().(*net.TCPAddr).Port
}

func TestHost(t *testing.T) {
	defer SillTSGate(0)
	SillTSGate(7455)
	if listen(7455) {
		t.Fatal("listening without a node")
	}
	peer, _, _, _ := testNodes(t)
	node := status()
	if node.DNSName != "sill-mac.lab.ts.net" || node.IP == "" || node.IPv6 == "" {
		t.Fatalf("missing host addresses: %+v", node)
	}
	// This TLS fixture's leaf certificate is the only trusted test root.
	fixture := httptest.NewTLSServer(nil)
	cert := fixture.TLS.Certificates[0]
	roots := x509.NewCertPool()
	roots.AddCert(fixture.Certificate())
	fixture.Close()
	var sessions atomic.Int32
	first, second := loopbackPort(t, cert, &sessions), loopbackPort(t, cert, &sessions)
	echo := func(ip string, port int) net.Conn {
		t.Helper()
		ctx, cancel := context.WithTimeout(t.Context(), 8*time.Second)
		defer cancel()
		dst := netip.AddrPortFrom(netip.MustParseAddr(ip), uint16(port))
		c, err := peer.Sys().Dialer.Get().NetstackDialTCP(ctx, dst)
		if err != nil {
			t.Fatal(err)
		}
		client := tls.Client(c, &tls.Config{
			RootCAs: roots, ServerName: "127.0.0.1",
			MinVersion: tls.VersionTLS13, NextProtos: []string{"sill/1"},
		})
		t.Cleanup(func() { client.Close() })
		client.SetDeadline(time.Now().Add(5 * time.Second))
		if err := client.HandshakeContext(ctx); err != nil {
			t.Fatal(err)
		}
		if client.ConnectionState().NegotiatedProtocol != "sill/1" {
			t.Fatal("missing Sill ALPN")
		}
		const data = "Sill host\x00\x01"
		if _, err := io.WriteString(client, data); err != nil {
			t.Fatal(err)
		}
		b := make([]byte, len(data))
		if _, err := io.ReadFull(client, b); err != nil || string(b) != data {
			t.Fatalf("echo: %q %v", b, err)
		}
		return client
	}
	closed := func(c net.Conn) {
		t.Helper()
		c.SetReadDeadline(time.Now().Add(time.Second))
		_, err := c.Read(make([]byte, 1))
		if ne, ok := err.(net.Error); err == nil || (ok && ne.Timeout()) {
			t.Fatalf("expected closed session, got %v", err)
		}
	}

	for _, bad := range []int{-1, 0, 22, 1023, 65536} {
		setGate(bad)
		if listen(bad) || status().ListenError == "" {
			t.Errorf("accepted invalid port %d", bad)
		}
	}
	if listen(first) {
		t.Fatal("listener ignored disabled port")
	}
	setGate(first)
	if !listen(first) || status().ListenPort != first || status().ListenError != "" {
		t.Fatal("listener did not start")
	}
	open := echo(node.IP, first)
	if !listen(first) {
		t.Fatal("repeated listener request failed")
	}
	echo(node.IPv6, first).Close()
	setGate(second)
	if listen(first) || status().ListenPort != 0 {
		t.Fatal("stale listener request remained active")
	}
	if !listen(second) || status().ListenPort != second {
		t.Fatal("port change failed")
	}
	closed(open)
	open = echo(node.IP, second)
	// Simulate the lifecycle queue being busy while the Mac switches off
	// Remote Access then re-enables it on the same port. The original
	// listener is still bound but must no longer forward new connections.
	SillTSGate(0)
	setGate(second)
	if status().ListenPort != 0 {
		t.Fatal("stale listener revived")
	}
	ctx, cancel := context.WithTimeout(t.Context(), 3*time.Second)
	defer cancel()
	stale, err := peer.Sys().Dialer.Get().NetstackDialTCP(ctx, netip.AddrPortFrom(netip.MustParseAddr(node.IP), uint16(second)))
	if err != nil {
		t.Fatal(err)
	}
	closed(stale)
	stale.Close()
	unlisten()
	unlisten()
	closed(open)
	if status().ListenPort != 0 || status().State != "Running" {
		t.Fatal("unlisten should only disable forwarding")
	}
	setGate(first)
	if !listen(first) {
		t.Fatal("could not reuse original port")
	}
	echo(node.IPv6, first)
	stop()
	// Once the WireGuard transport is down, a remote TCP FIN may never be
	// delivered. Verify the local service has lost every relay connection.
	waitFor(t, "local TLS sessions to close", func() bool { return sessions.Load() == 0 })
	if listen(first) || status().ListenPort != 0 {
		t.Fatal("forwarding survived stop")
	}
}
