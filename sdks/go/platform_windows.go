//go:build windows

package logspy

import (
	"strconv"
	"syscall"
)

func windowsVersion() string {
	v, err := syscall.GetVersion()
	if err != nil {
		return "0"
	}
	return strconv.Itoa(int(v&0xff)) + "." + strconv.Itoa(int(v>>8&0xff))
}
