// Package rsworker is a client of rs-worker, the Rust worker. Its code is generated from the OpenRPC document that the worker prints, which is kept in openrpc.json.
//
// Run `go generate` here to fetch the document from the worker again and regenerate the client.
package rsworker

// WorkerPath is the rs-worker to run, fixed for now.
const WorkerPath = "/home/knaka/bin/rs-worker"

//go:generate go run github.com/knaka/src/cmd-sandbox/openrpcgen schema -worker ../../../.target/debug/rs-worker -o openrpc.json
//go:generate go run github.com/knaka/src/cmd-sandbox/openrpcgen client -schema openrpc.json -package rsworker -o client_gen.go
