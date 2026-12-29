//go:build !darwin || ios

package main

// Only the Mac host accepts incoming connections over the tailnet.
const nodeHostname = "sill-ios"

type incoming struct{}

func (*incoming) close()             {}
func (*incoming) describe(*snapshot) {}
