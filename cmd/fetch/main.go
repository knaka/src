// Main for `fetch` command.
package main

import (
	"fmt"
	"io"
	"log"
	"os"

	"github.com/knaka/go-utils/net"
	"github.com/spf13/pflag"

	//revive:disable-next-line:dot-imports
	. "github.com/knaka/go-utils"
	_ "github.com/knaka/go-utils/initwait"
)

const appID = "fetch"

func showUsage(cmdln *pflag.FlagSet, stderr io.Writer) {
	fmt.Fprintf(os.Stderr, "Usage: %s [options] url\n", appID)
	cmdln.SetOutput(stderr)
	cmdln.PrintDefaults()
}

func fetchEntry(args []string) (err error) {
	defer Catch(&err)
	flags := pflag.NewFlagSet(appID, pflag.ContinueOnError)
	var shouldPrintHelp bool
	flags.BoolVarP(&shouldPrintHelp, "help", "h", false, "Show help")
	err = flags.Parse(args)
	if err != nil {
		return
	}
	args = flags.Args()
	if shouldPrintHelp {
		showUsage(flags, os.Stderr)
		return
	}
	for _, arg := range args {
		Must(net.Fetch(arg, net.WithVerbose(true)))
	}
	return
}

func main() {
	err := fetchEntry(os.Args[1:])
	if err != nil {
		log.Fatalf("%s: %v\n", appID, err)
	}
}
