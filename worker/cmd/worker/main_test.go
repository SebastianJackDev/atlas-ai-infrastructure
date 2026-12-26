package main

import (
	"context"
	"strings"
	"testing"
)

func TestExecuteEcho(t *testing.T) {
	got, err := execute(context.Background(), Task{ID: "task-1", Kind: "echo", Input: map[string]any{"hello": "world"}})
	if err != nil {
		t.Fatal(err)
	}
	if got["taskId"] != "task-1" {
		t.Fatalf("unexpected output: %#v", got)
	}
}

func TestExecuteRejectsUnknownKind(t *testing.T) {
	_, err := execute(context.Background(), Task{Kind: "unknown"})
	if err == nil {
		t.Fatal("expected unsupported kind error")
	}
}

func TestExecuteHonorsCancellation(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := execute(ctx, Task{Kind: "echo"}); err == nil {
		t.Fatal("expected canceled context")
	}
}

func TestParseWorkerConcurrencyDefaults(t *testing.T) {
	got, err := parseWorkerConcurrency("")
	if err != nil || got != 4 {
		t.Fatalf("got %d, err %v", got, err)
	}
}

func TestParseWorkerConcurrencyBounds(t *testing.T) {
	for _, value := range []string{"0", "65", "invalid", "-1"} {
		if _, err := parseWorkerConcurrency(value); err == nil {
			t.Fatalf("expected error for %q", value)
		}
	}
	for _, value := range []string{"1", "8", "64"} {
		if got, err := parseWorkerConcurrency(value); err != nil || got < 1 || got > 64 {
			t.Fatalf("unexpected result for %q: %d %v", value, got, err)
		}
	}
}

func TestValidTenantID(t *testing.T) {
	for _, value := range []string{"tenant_a", "Tenant-42", "a"} {
		if !validTenantID(value) {
			t.Fatalf("expected valid tenant ID %q", value)
		}
	}
	for _, value := range []string{"", "../tenant", "tenant.name", "a" + strings.Repeat("b", 50)} {
		if validTenantID(value) {
			t.Fatalf("expected invalid tenant ID %q", value)
		}
	}
}
