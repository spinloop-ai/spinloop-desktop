SWIFT ?= swift
OPENSPEC ?= npx openspec
MACOS_DIR := macos

.PHONY: all build test contract-test package validate

all: build test

build:
	cd $(MACOS_DIR) && $(SWIFT) build

test:
	cd $(MACOS_DIR) && $(SWIFT) test

contract-test:
	cd $(MACOS_DIR) && $(SWIFT) test --filter ContractTests

package:
	cd $(MACOS_DIR) && ./Scripts/package-app.sh release

validate:
	$(OPENSPEC) validate --all --strict
