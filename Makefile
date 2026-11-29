# One place for every command. Tool versions are listed in scripts/install-tools.sh.
#
#   make check                      everything CI checks, before every push
#   make plan    TARGET=dev/azure   show what would change
#   make apply   TARGET=dev/azure   create or update the cluster, then the platform on it
#   make destroy TARGET=dev/azure   remove both
#
# TARGET is a folder under live/. The default is the free one on your own machine.
TARGET ?= local/kind

.PHONY: lint test scan check plan apply destroy kubeconfig lock

lint:  ## formatting, Terragrunt files, each target's inputs against its module, tflint
	tofu fmt -check -recursive
	terragrunt hcl fmt --check
	TF_VAR_state_passphrase=unused terragrunt hcl validate --inputs
	tflint --recursive --config "$(CURDIR)/.tflint.hcl"

test:  ## validate and test every module with mocked providers. Touches no cloud and costs nothing
	@for m in modules/*/; do echo "== $$m"; (cd "$$m" && tofu init -backend=false -input=false >/dev/null && tofu validate && tofu test) || exit 1; done

scan:  ## the config scan CI runs: risky cloud and cluster settings
	trivy config --severity HIGH,CRITICAL --exit-code 1 .

check: lint test scan

plan apply destroy:
	cd live/$(TARGET) && terragrunt run --all $@

kubeconfig:  ## write the cluster's kubeconfig to a file in this folder
	cd live/$(TARGET)/cluster && terragrunt output -raw kubeconfig > "$(CURDIR)/kubeconfig-$(subst /,-,$(TARGET)).yaml"
	chmod 600 "$(CURDIR)/kubeconfig-$(subst /,-,$(TARGET)).yaml"
	@echo "export KUBECONFIG=$(CURDIR)/kubeconfig-$(subst /,-,$(TARGET)).yaml"

lock:  ## after changing a provider version: refresh the lock files for CI, ARM servers and Apple Silicon
	@for m in modules/*/; do (cd "$$m" && tofu init -backend=false -input=false -upgrade >/dev/null && tofu providers lock -platform=linux_amd64 -platform=linux_arm64 -platform=darwin_arm64) || exit 1; done
