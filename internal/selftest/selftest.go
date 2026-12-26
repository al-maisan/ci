// Package selftest gives the self job in ci.yml a package to check: go-deps.yml
// runs govulncheck, go build and go vet on ./..., and the rest of this repo
// holds no Go code.
package selftest

// Name is used by the test, so go vet has something to look at.
func Name() string { return "selftest" }
