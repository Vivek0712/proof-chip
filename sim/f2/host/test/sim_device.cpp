// Stand-in for libfpga_mgmt: the "FPGA" is a Verilator model of proofchip_f2,
// driven through its AXI4-Lite pins. It tests the logic of proofchip_run.c
// against the real RTL. It says nothing about the real SDK, PCIe or Shell.
//
// SIM_FAULT=noafi    every read returns all ones, as with no AFI loaded
// SIM_FAULT=badmem   bit 0 of memory word 5 reads inverted
// SIM_FAULT=readerr  the 40th read returns an error
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "Vproofchip_f2.h"
#include "fpga_mgmt.h"
#include "fpga_pci.h"
#include "verilated.h"

static VerilatedContext *ctx;
static Vproofchip_f2 *top;
static const char *fault = "";
static int reads;

static void tick() {
    top->clk = 0;
    top->eval();
    top->clk = 1;
    top->eval();
}

static void hang(const char *what) {
    fprintf(stderr, "sim: %s got no answer\n", what);
    exit(99);
}

static void bus_write(uint32_t addr, uint32_t data) {
    bool aw = true, w = true, b = true;
    top->s_axil_awaddr = addr;
    top->s_axil_wdata = data;
    top->s_axil_wstrb = 0xF;
    top->s_axil_bready = 1;
    for (int n = 0; aw || w || b; n++) {
        if (n > 100) hang("write");
        top->s_axil_awvalid = aw;
        top->s_axil_wvalid = w;
        bool aw_hs = aw && top->s_axil_awready;
        bool w_hs = w && top->s_axil_wready;
        bool b_hs = top->s_axil_bvalid;
        tick();
        if (aw_hs) aw = false;
        if (w_hs) w = false;
        if (b_hs) b = false;
    }
    top->s_axil_bready = 0;
}

static uint32_t bus_read(uint32_t addr) {
    bool ar = true;
    top->s_axil_araddr = addr;
    top->s_axil_rready = 1;
    for (int n = 0; n < 100; n++) {
        top->s_axil_arvalid = ar;
        bool ar_hs = ar && top->s_axil_arready;
        bool r_hs = top->s_axil_rvalid;
        uint32_t data = top->s_axil_rdata;
        tick();
        if (ar_hs) ar = false;
        if (r_hs) {
            top->s_axil_rready = 0;
            return data;
        }
    }
    hang("read");
    return 0;
}

extern "C" {

int fpga_mgmt_init(void) {
    if (const char *f = getenv("SIM_FAULT")) fault = f;
    return 0;
}

int fpga_mgmt_close(void) { return 0; }

const char *fpga_mgmt_strerror(int err) { return err ? "simulated error" : "ok"; }

int fpga_pci_attach(int, int pf, int bar, uint32_t flags, pci_bar_handle_t *handle) {
    if (pf != FPGA_APP_PF || bar != APP_PF_BAR0 || flags != 0) return -1;
    ctx = new VerilatedContext;
    top = new Vproofchip_f2{ctx};
    top->rst_n = 0;
    for (int i = 0; i < 5; i++) tick();
    top->rst_n = 1;
    for (int i = 0; i < 5; i++) tick();
    *handle = 0;
    return 0;
}

int fpga_pci_detach(pci_bar_handle_t handle) {
    if (handle != 0) return -1;
    // The test checks that the program always leaves the core stopped.
    fprintf(stderr, "sim: detach with CONTROL=%u\n", bus_read(0x08));
    top->final();
    delete top;
    delete ctx;
    return 0;
}

int fpga_pci_poke(pci_bar_handle_t handle, uint64_t offset, uint32_t value) {
    if (handle != 0 || offset % 4) return -1;
    bus_write((uint32_t)offset, value);
    return 0;
}

int fpga_pci_peek(pci_bar_handle_t handle, uint64_t offset, uint32_t *value) {
    if (handle != 0 || offset % 4) return -1;
    if (!strcmp(fault, "readerr") && ++reads == 40) return -1;
    for (int i = 0; i < 20; i++) tick();   // PCIe reads are slow
    *value = bus_read((uint32_t)offset);
    if (!strcmp(fault, "noafi")) *value = 0xFFFFFFFFu;
    if (!strcmp(fault, "badmem") && offset == 0x10014) *value ^= 1;
    return 0;
}

}
