//go:build !windows && !linux

package main

import (
	"fmt"
	"runtime"
)

// processStartTime is not implemented on this OS. Use `ps -o lstart= -p <pid>` there.
func processStartTime(_ uint32) (uint64, error) {
	return 0, fmt.Errorf("not supported on %s", runtime.GOOS)
}
