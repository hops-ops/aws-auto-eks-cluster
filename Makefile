SHELL := /bin/bash

PACKAGE ?= configuration-aws-auto-eks-cluster
XRD_DIR := apis/autoeksclusters
COMPOSITION := $(XRD_DIR)/composition.yaml
DEFINITION := $(XRD_DIR)/definition.yaml
CONFIGURATION := $(XRD_DIR)/configuration.yaml
EXAMPLE_DEFAULT := examples/autoeksclusters/standard.yaml
RENDER_TESTS := $(wildcard tests/test-*)
E2E_TESTS := $(wildcard tests/e2etest-*)

clean:
	rm -rf _output
	rm -rf .up
	rm -f $(CONFIGURATION)

build:
	up project build

generate-configuration:
	@set -euo pipefail; \
	hops validate generate-configuration --path . --api-path "$(XRD_DIR)"

# Examples list - mirrors GitHub Actions workflow
# Format: example_path::observed_resources_path (observed_resources_path is optional)
# Step 1: IAM roles/policy/KMS ready -> renders cluster, attachments
# Step 2: Cluster ready -> renders ClusterAuth, access entries, OIDC
# Step 3: ClusterAuth ready -> renders ProviderConfigs, NodeClass/NodePool
# Step 4: ProviderConfigs ready -> renders Usage for ProviderConfig->ClusterAuth ordering
# Step 5: NodeClass/NodePool ready -> renders Usage for deletion ordering
EXAMPLES := \
    examples/autoeksclusters/minimal.yaml:: \
    examples/autoeksclusters/standard.yaml:: \
    examples/autoeksclusters/with-network.yaml:: \
    examples/autoeksclusters/import.yaml:: \
    examples/autoeksclusters/test/example.yaml::examples/autoeksclusters/test/mocks/observed-resources/steps/1 \
    examples/autoeksclusters/test/example.yaml::examples/autoeksclusters/test/mocks/observed-resources/steps/2 \
    examples/autoeksclusters/test/example.yaml::examples/autoeksclusters/test/mocks/observed-resources/steps/3 \
    examples/autoeksclusters/test/example.yaml::examples/autoeksclusters/test/mocks/observed-resources/steps/4 \
    examples/autoeksclusters/test/example.yaml::examples/autoeksclusters/test/mocks/observed-resources/steps/5 \
    examples/autoeksclusters/with-network/test/example.yaml::examples/autoeksclusters/with-network/test/mocks/observed-resources/steps/1 \
    examples/autoeksclusters/import-observe.yaml:: \
    examples/autoeksclusters/import-observe.yaml::examples/autoeksclusters/import-observe/test/mocks/observed-resources/steps/1 \
    examples/autoeksclusters/import-observe-access-entries.yaml::examples/autoeksclusters/import-observe/test/mocks/observed-resources/steps/1 \
    examples/autoeksclusters/import-observe-console.yaml::examples/autoeksclusters/import-observe-console/test/mocks/observed-resources/steps/1 \
    examples/autoeksclusters/import-observe-addons.yaml::examples/autoeksclusters/import-observe/test/mocks/observed-resources/steps/1

# Render all examples (parallel execution, output shown per-job when complete)
render\:all:
	@tmpdir=$$(mktemp -d); \
	pids=""; \
	for entry in $(EXAMPLES); do \
		example=$${entry%%::*}; \
		observed=$${entry#*::}; \
		outfile="$$tmpdir/$$(echo $$entry | tr '/:' '__')"; \
		( \
			if [ -n "$$observed" ]; then \
				echo "=== Rendering $$example with observed-resources $$observed ==="; \
				up composition render --xrd=$(DEFINITION) $(COMPOSITION) $$example --observed-resources=$$observed; \
			else \
				echo "=== Rendering $$example ==="; \
				up composition render --xrd=$(DEFINITION) $(COMPOSITION) $$example; \
			fi; \
			echo "" \
		) > "$$outfile" 2>&1 & \
		pids="$$pids $$!:$$outfile"; \
	done; \
	failed=0; \
	for pair in $$pids; do \
		pid=$${pair%%:*}; \
		outfile=$${pair#*:}; \
		if ! wait $$pid; then failed=1; fi; \
		cat "$$outfile"; \
	done; \
	rm -rf "$$tmpdir"; \
	exit $$failed

# Validate all examples (parallel execution, output shown per-job when complete)
validate\:all: generate-configuration
	@tmpdir=$$(mktemp -d); \
	pids=""; \
	for entry in $(EXAMPLES); do \
		example=$${entry%%::*}; \
		observed=$${entry#*::}; \
		outfile="$$tmpdir/$$(echo $$entry | tr '/:' '__')"; \
		( \
			if [ -n "$$observed" ]; then \
				echo "=== Validating $$example with observed-resources $$observed ==="; \
				up composition render --xrd=$(DEFINITION) $(COMPOSITION) $$example \
					--observed-resources=$$observed --include-full-xr --quiet | \
					crossplane beta validate $(XRD_DIR) --error-on-missing-schemas -; \
			else \
				echo "=== Validating $$example ==="; \
				up composition render --xrd=$(DEFINITION) $(COMPOSITION) $$example \
					--include-full-xr --quiet | \
					crossplane beta validate $(XRD_DIR) --error-on-missing-schemas -; \
			fi; \
			echo "" \
		) > "$$outfile" 2>&1 & \
		pids="$$pids $$!:$$outfile"; \
	done; \
	failed=0; \
	for pair in $$pids; do \
		pid=$${pair%%:*}; \
		outfile=$${pair#*:}; \
		if ! wait $$pid; then failed=1; fi; \
		cat "$$outfile"; \
	done; \
	rm -rf "$$tmpdir"; \
	exit $$failed

# Shorthand aliases
.PHONY: render validate generate-configuration
render: ; @$(MAKE) 'render:all'
validate: ; @$(MAKE) generate-configuration 'validate:all'

# Single example targets
render\:%:
	@example="examples/autoeksclusters/$*.yaml"; \
	up composition render --xrd=$(DEFINITION) $(COMPOSITION) $$example

validate\:%: generate-configuration
	@example="examples/autoeksclusters/$*.yaml"; \
	up composition render --xrd=$(DEFINITION) $(COMPOSITION) $$example \
		--include-full-xr --quiet | \
		crossplane beta validate $(XRD_DIR) --error-on-missing-schemas -

test:
	up test run $(RENDER_TESTS)

e2e:
	up test run $(E2E_TESTS) --e2e

publish:
	@if [ -z "$(tag)" ]; then echo "Error: tag is not set. Usage: make publish tag=<version>"; exit 1; fi
	up project build --push --tag $(tag)
