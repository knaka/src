// Main package.
package main

import (
	"fmt"
	"io"
	"log"
	"os"

	"github.com/k0kubun/pp"
	"github.com/knaka/src/lib/obfuscate"

	"github.com/spf13/pflag"
	"golang.org/x/term"

	//lint:ignore ST1001
	//nolint:staticcheck
	//revive:disable-next-line:dot-imports
	. "github.com/knaka/go-utils"
)

var appID = "obfuscate"

type obfuscateParams struct {
	exeName string
	stdin   io.Reader
	stdout  io.Writer
	stderr  io.Writer
	isTerm  bool
	args    []string

	verbose bool
	colored bool
}

// obfuscateEntry is the entry point.
func obfuscateEntry(_ *obfuscateParams) (err error) {
	data := []byte{0x00, 0x00, 0x00, 0x00}
	ret := obfuscate.Bytes(data)
	Ignore(pp.Println(ret))
	return
}

func main() {
	params := obfuscateParams{
		exeName: appID,
		stdin:   os.Stdin,
		stdout:  os.Stdout,
		stderr:  os.Stderr,
		isTerm:  term.IsTerminal(int(os.Stdout.Fd())),
	}
	var shouldPrintHelp bool
	pflag.BoolVarP(&shouldPrintHelp, "help", "h", false, "show help")

	pflag.Usage = func() {
		fmt.Fprintf(os.Stderr, "Usage: %s [flags] [arg...]\n\nFlags:\n", appID)
		pflag.PrintDefaults()
	}
	pflag.BoolVarP(&params.verbose, "verbose", "v", false, "verbosity")
	pflag.BoolVarP(&params.colored, "coloroed", "c", params.isTerm, "colored")

	pflag.Parse()
	params.args = pflag.Args()
	if shouldPrintHelp {
		pflag.Usage()
		return
	}
	err := obfuscateEntry(&params)
	if err != nil {
		log.Fatalf("%s: %v\n", appID, err)
	}
}
