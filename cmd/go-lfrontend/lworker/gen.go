// Package lworker is a client of lworker, the Lean worker. Its code is generated from the OpenRPC document that the worker prints, which is kept in openrpc.json.
//
// Run `go generate` here to fetch the document from the worker again and regenerate the client.
package lworker

// WorkerPath is the lworker to run by default, looked up in $PATH, where lean:install puts its shim.
const WorkerPath = "lworker"

//go:generate go run github.com/knaka/src/cmd-sandbox/openrpcgen schema -worker ../../../.lake/build/bin/lworker -o openrpc.json
//go:generate go run github.com/knaka/src/cmd-sandbox/openrpcgen client -schema openrpc.json -package lworker -o client_gen.go
