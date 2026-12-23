/* Stand-in for the aws-fpga SDK header: only what proofchip_run.c uses. */
#ifndef FPGA_MGMT_H
#define FPGA_MGMT_H
#ifdef __cplusplus
extern "C" {
#endif
int fpga_mgmt_init(void);
int fpga_mgmt_close(void);
const char *fpga_mgmt_strerror(int err);
#ifdef __cplusplus
}
#endif
#endif
