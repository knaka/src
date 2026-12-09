package main

import (
	"context"
	"io"
	"log"

	"github.com/testcontainers/testcontainers-go"
	"github.com/testcontainers/testcontainers-go/modules/postgres"
	"github.com/testcontainers/testcontainers-go/wait"
)

func main() {
	ctx := context.Background()
	postgresContainer, err := postgres.Run(
		ctx, "pgvector/pgvector:0.8.0-pg16",
		// Same as postgres.BasicWaitStrategies(), but skip the in-container port check:
		// it relies on /proc/net/tcp, nc or bash's /dev/tcp, none of which work on dockless.
		testcontainers.WithAdditionalWaitStrategy(
			wait.ForLog("database system is ready to accept connections").WithOccurrence(2),
			wait.ForListeningPort("5432/tcp").SkipInternalCheck(),
		),
		testcontainers.WithLogger(log.New(io.Discard, "", log.LstdFlags)),
	)
	if err != nil {
		log.Printf("9265e73 %v", err)
		return
	}

	defer func() {
		if err := testcontainers.TerminateContainer(postgresContainer); err != nil {
			log.Printf("failed to terminate container: %s", err)
		}
	}()
}
