package main

import (
	"bufio"
	"context"
	"crypto/tls"
	"encoding/base64"
	"io"
	"net/http/httptest"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"tailscale.com/envknob"
	"tailscale.com/net/netns"
	"tailscale.com/tsnet"
	"tailscale.com/tstest/integration"
	"tailscale.com/tstest/integration/testcontrol"
	"tailscale.com/types/logger"
)

// Two real tsnet nodes share a test control server, DERP and STUN on loopback.
// Only the iOS process runs the Sill bridge. The Mac peer is a TLS echo server.
func TestSimulator(t *testing.T) {
	udid, out := os.Getenv("SILL_SIMULATOR_UDID"), os.Getenv("SILL_SMOKE_DIR")
	if len(udid) != 36 || !filepath.IsAbs(out) {
		t.Fatal("Run this test via Simulator/run.sh")
	}
	dir, err := os.MkdirTemp(out, "state.")
	if err != nil {
		t.Fatal(err)
	}
	defer os.RemoveAll(dir)

	netns.SetEnabled(false)
	defer netns.SetEnabled(true)
	envknob.SetenvForTest(t, "TS_DISABLE_PORTMAPPER", "1")
	credentials := []string{"TS_AUTHKEY", "TS_AUTH_KEY", "TS_CLIENT_SECRET", "TS_CLIENT_ID", "TS_ID_TOKEN", "TS_AUDIENCE", "TSNET_FORCE_LOGIN"}
	for _, name := range credentials {
		t.Setenv(name, "")
	}
	control := &testcontrol.Server{
		DERPMap:        integration.RunDERPAndSTUN(t, logger.Discard, "127.0.0.1"),
		RequireAuth:    true,
		MagicDNSDomain: "lab.ts.net",
		Logf:           logger.Discard,
	}
	control.HTTPTestServer = httptest.NewServer(control)
	defer control.HTTPTestServer.Close()
	ctx, cancel := context.WithTimeout(t.Context(), 60*time.Second)
	defer cancel()

	mac := &tsnet.Server{
		Dir: filepath.Join(dir, "mac"), Hostname: "mac",
		ControlURL: control.BaseURL(), UserLogf: logger.Discard,
	}
	defer mac.Close()
	ips := login(t, ctx, control, mac)
	pin := serveEcho(t, mac)
	sim := exec.CommandContext(ctx, "xcrun", "simctl", "spawn", "--standalone", udid,
		filepath.Join(out, "probe"), filepath.Join(dir, "ios"), ips[0].String(), ips[1].String(), "mac.lab.ts.net")
	sim.Env = append(os.Environ(),
		"SIMCTL_CHILD_SILL_LOCAL_TEST_PIN="+pin,
		"SIMCTL_CHILD_TS_CONTROL_URL="+control.BaseURL(),
		"SIMCTL_CHILD_TS_DISABLE_PORTMAPPER=1",
	)
	for _, name := range credentials {
		sim.Env = append(sim.Env, "SIMCTL_CHILD_"+name+"=")
	}
	stdout, err := sim.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	sim.Stderr = os.Stderr
	if err := sim.Start(); err != nil {
		t.Fatal(err)
	}
	scanner := bufio.NewScanner(stdout)
	auth, passed := false, false
	for scanner.Scan() {
		line := scanner.Text()
		if url, ok := strings.CutPrefix(line, "AUTH "); ok {
			auth = strings.HasPrefix(url, control.BaseURL()+"/auth/") && control.CompleteAuth(url)
			t.Logf("completed local login: %v", auth)
			continue
		}
		if line == "PASS" {
			passed = true
		}
		t.Log(line)
	}
	if err := sim.Wait(); err != nil {
		t.Fatal(err)
	}
	if err := scanner.Err(); err != nil {
		t.Fatal(err)
	}
	if !auth || !passed || control.NumNodes() != 2 {
		t.Fatal("expected login, echo, and restart without a new identity")
	}
}

func login(t *testing.T, ctx context.Context, control *testcontrol.Server, mac *tsnet.Server) []netip.Addr {
	t.Helper()
	client, err := mac.LocalClient()
	if err != nil {
		t.Fatal(err)
	}
	for {
		state, err := client.Status(ctx)
		if err != nil {
			t.Fatal(err)
		}
		if strings.HasPrefix(state.AuthURL, control.BaseURL()+"/auth/") {
			control.CompleteAuth(state.AuthURL)
		}
		if state.BackendState == "Running" && len(state.TailscaleIPs) == 2 {
			return state.TailscaleIPs
		}
		select {
		case <-ctx.Done():
			t.Fatal("local peer login timed out")
		case <-time.After(30 * time.Millisecond):
		}
	}
}

// Reuse Go's standard test certificate and send the DER leaf to Swift for pinning.
func serveEcho(t *testing.T, mac *tsnet.Server) string {
	t.Helper()
	fixture := httptest.NewTLSServer(nil)
	certs := fixture.TLS.Certificates
	fixture.Close()
	listener, err := mac.Listen("tcp", ":7654")
	if err != nil {
		t.Fatal(err)
	}
	cfg := &tls.Config{Certificates: certs, MinVersion: tls.VersionTLS13, NextProtos: []string{"sill/1"}}
	go func() {
		for {
			c, err := listener.Accept()
			if err != nil {
				return
			}
			go func() {
				conn := tls.Server(c, cfg)
				defer conn.Close()
				if err := conn.Handshake(); err == nil && conn.ConnectionState().NegotiatedProtocol == "sill/1" {
					io.Copy(conn, conn)
				}
			}()
		}
	}()
	return base64.StdEncoding.EncodeToString(certs[0].Certificate[0])
}
