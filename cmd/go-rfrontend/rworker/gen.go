// Package rworker is a client of rworker, the Rust worker. Its code is generated from the OpenRPC document that the worker prints, which is kept in openrpc.json.
//
// Run `go generate` here to fetch the document from the worker again and regenerate the client.
package rworker

// WorkerPath is the rworker to run, fixed for now.
const WorkerPath = "/home/knaka/bin/rworker"

//go:generate go run github.com/knaka/src/cmd-sandbox/openrpcgen schema -worker ../../../.target/debug/rworker -o openrpc.json
//go:generate go run github.com/knaka/src/cmd-sandbox/openrpcgen client -schema openrpc.json -package rworker -o client_gen.go
