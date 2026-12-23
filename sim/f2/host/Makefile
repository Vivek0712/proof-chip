# proofchip_run: host program for cl_proofchip on AWS F2 (docs/f2.md section 11).
#
# On an F2 instance, after "source sdk_setup.sh" in the aws-fpga clone:
#   make            build proofchip_run against $(SDK_DIR)/userspace
# Anywhere with Verilator, without the SDK or an FPGA:
#   make test       run the same source against the RTL in simulation

SDK_USERSPACE := $(SDK_DIR)/userspace
CFLAGS        ?= -O2 -g
WARN          := -std=gnu11 -Wall -Wextra -Werror

.PHONY: all test clean check_env

all: proofchip_run

check_env:
ifndef SDK_DIR
	$(error SDK_DIR is not set. Run "source sdk_setup.sh" in the aws-fpga clone)
endif

proofchip_run: proofchip_run.c | check_env
	$(CC) $(CFLAGS) $(WARN) -I$(SDK_USERSPACE)/include -o $@ $< \
		-L$(SDK_USERSPACE)/lib/so -lfpga_mgmt

test:
	test/run-test.sh

clean:
	$(RM) proofchip_run
