.DEFAULT_GOAL := help
.PHONY: help tools check local-up local-down clusters bootstrap test memory share

help: ## Show this list
	@awk -F':.*## ' '/^[a-z-]+:.*## / {printf "  %-12s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

tools: ## Download the pinned tools into .bin
	@scripts/install-tools.sh

check: ## Check tools, versions and free memory
	@scripts/check.sh

local-up: tools ## Create two kind clusters and install everything
	@scripts/check.sh
	@environments/local/up.sh
	@bootstrap/run.sh

local-down: ## Delete the kind clusters
	@environments/local/down.sh

test: ## Run all tests. Some of them: make test only="3 40"
	@tests/run.sh $(only)

clusters: ## Only create the kind clusters
	@environments/local/up.sh

bootstrap: ## Only install everything on existing clusters
	@bootstrap/run.sh

memory: ## Show memory used by the kind clusters
	@scripts/memory.sh

share: ## Show each cluster's share of the answers
	@scripts/share.sh
