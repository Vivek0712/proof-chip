/* Stand-in for the aws-fpga SDK header: only what proofchip_run.c uses.
 * The functions are in sim_device.cpp. */
#ifndef FPGA_PCI_H
#define FPGA_PCI_H
#include <stdint.h>

#define FPGA_SLOT_MAX 8
#define PCI_BAR_HANDLE_INIT (-1)
enum { FPGA_APP_PF = 0 };
enum { APP_PF_BAR0 = 0 };
typedef int pci_bar_handle_t;

#ifdef __cplusplus
extern "C" {
#endif
int fpga_pci_attach(int slot_id, int pf_id, int bar_id, uint32_t flags, pci_bar_handle_t *handle);
int fpga_pci_detach(pci_bar_handle_t handle);
int fpga_pci_poke(pci_bar_handle_t handle, uint64_t offset, uint32_t value);
int fpga_pci_peek(pci_bar_handle_t handle, uint64_t offset, uint32_t *value);
#ifdef __cplusplus
}
#endif
#endif
