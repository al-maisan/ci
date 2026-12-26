package selftest

import "testing"

func TestName(t *testing.T) {
	if got := Name(); got != "selftest" {
		t.Fatalf("Name() = %q", got)
	}
}
