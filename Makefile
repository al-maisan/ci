.PHONY: ci test lint

# What CI runs (go-ci.yml on this repo).
ci: lint test

lint:
	test -z "$$(gofmt -l .)" || { gofmt -l .; exit 1; }
	go vet ./...
	shellcheck scripts/*.sh
	go tool actionlint

test:
	go test ./...
	for t in scripts/*_test.sh; do "$$t" || exit 1; done
