/*
 * proofchip_run: load an RV32I program into cl_proofchip on an AWS F2 FPGA,
 * run it and print the result. See docs/f2.md sections 3, 6 and 11.
 *
 * Exit codes: 0 the program ended normally (and A0 matched --expect-a0),
 *             1 the run failed or timed out,
 *             2 usage, file or PCIe error.
 */
#include <errno.h>
#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include <fpga_mgmt.h>
#include <fpga_pci.h>

enum { EXIT_GOOD = 0, EXIT_RUN = 1, EXIT_SETUP = 2 };

/* Register offsets in AppPF BAR0 (OCL) */
#define REG_ID         0x00
#define REG_VERSION    0x04
#define REG_CONTROL    0x08
#define REG_STATUS     0x0C
#define REG_CYCLES_LO  0x10
#define REG_CYCLES_HI  0x14
#define REG_RETIRED_LO 0x18
#define REG_RETIRED_HI 0x1C
#define REG_A0         0x20
#define REG_PC         0x24
#define REG_MEM_BYTES  0x28
#define MEM_WINDOW     0x10000

#define ID_VALUE       0x50434632u   /* "PCF2" */
#define VERSION_MAJOR  1u
#define MAX_MEM_BYTES  0x10000u

#define CONTROL_STOP   1u            /* core held in reset, memory writable */
#define CONTROL_RUN    2u

#define ST_HALTED      (1u << 0)
#define ST_TRAPPED     (1u << 1)
#define ST_DONE        (1u << 2)
#define ST_BUS_ERR     (1u << 3)
#define ST_RUNNING     (1u << 4)
#define ST_WR_DENIED   (1u << 5)
#define ST_GOOD        (ST_HALTED | ST_DONE)

#define CLOCK_MHZ      250.0

struct options {
    int         slot;
    uint32_t    timeout_ms;
    bool        have_expect;
    uint32_t    expect_a0;
    bool        have_dump;
    uint32_t    dump_addr;
    uint32_t    dump_words;
    const char *file;
};

static void usage(FILE *f)
{
    fprintf(f,
        "usage: proofchip_run [--slot N] [--timeout-ms T] [--expect-a0 V]\n"
        "                     [--dump ADDR:WORDS] program.{bin,hex}\n"
        "  --slot N           FPGA slot (default 0)\n"
        "  --timeout-ms T     time limit for the run (default 5000)\n"
        "  --expect-a0 V      fail if the result is not V\n"
        "  --dump ADDR:WORDS  print memory after the run; ADDR is a core address\n"
        "Numbers may be decimal or 0x hexadecimal.\n");
}

/* ------------------------------------------------------------- PCIe access */

static int dev_poke(pci_bar_handle_t bar, uint64_t offset, uint32_t value)
{
    int rc = fpga_pci_poke(bar, offset, value);

    if (rc)
        fprintf(stderr, "error: write to offset 0x%" PRIx64 ": %s\n", offset,
                fpga_mgmt_strerror(rc));
    return rc;
}

static int dev_peek(pci_bar_handle_t bar, uint64_t offset, uint32_t *value)
{
    int rc = fpga_pci_peek(bar, offset, value);

    if (rc)
        fprintf(stderr, "error: read from offset 0x%" PRIx64 ": %s\n", offset,
                fpga_mgmt_strerror(rc));
    return rc;
}

static int dev_peek64(pci_bar_handle_t bar, uint64_t offset_lo, uint64_t *value)
{
    uint32_t lo, hi;

    if (dev_peek(bar, offset_lo, &lo) || dev_peek(bar, offset_lo + 4, &hi))
        return -1;
    *value = ((uint64_t)hi << 32) | lo;
    return 0;
}

/* ------------------------------------------------------------ program file */

static bool ends_with(const char *s, const char *end)
{
    size_t n = strlen(s), m = strlen(end);

    return n >= m && strcmp(s + n - m, end) == 0;
}

/* Reads at most max words. Returns the number of words, or -1. */
static int read_bin(FILE *f, const char *name, uint32_t *image, uint32_t max)
{
    uint32_t bytes = 0;
    int c;

    memset(image, 0, (size_t)max * 4);
    while ((c = fgetc(f)) != EOF) {
        if (bytes == max * 4) {
            fprintf(stderr, "error: %s is larger than %" PRIu32 " bytes\n", name, max * 4);
            return -1;
        }
        image[bytes / 4] |= (uint32_t)c << (8 * (bytes % 4));
        bytes++;
    }
    return (int)((bytes + 3) / 4);
}

/* One 32-bit word in hexadecimal per line. */
static int read_hex(FILE *f, const char *name, uint32_t *image, uint32_t max)
{
    char line[64];
    uint32_t n = 0;

    while (fgets(line, sizeof line, f)) {
        size_t digits = strspn(line, "0123456789abcdefABCDEF");

        if (digits < 1 || digits > 8 || line[digits + strspn(line + digits, " \t\r\n")] != '\0') {
            fprintf(stderr, "error: %s, line %" PRIu32 ": not one 32-bit hex word\n", name, n + 1);
            return -1;
        }
        if (n == max) {
            fprintf(stderr, "error: %s is larger than %" PRIu32 " bytes\n", name, max * 4);
            return -1;
        }
        image[n++] = (uint32_t)strtoul(line, NULL, 16);
    }
    return (int)n;
}

static int read_image(const char *name, uint32_t *image, uint32_t max)
{
    bool hex = ends_with(name, ".hex");
    FILE *f;
    int n;

    if (!hex && !ends_with(name, ".bin")) {
        fprintf(stderr, "error: %s: the file name must end in .bin or .hex\n", name);
        return -1;
    }
    f = fopen(name, "rb");
    if (!f) {
        fprintf(stderr, "error: %s: %s\n", name, strerror(errno));
        return -1;
    }
    n = hex ? read_hex(f, name, image, max) : read_bin(f, name, image, max);
    if (n >= 0 && ferror(f)) {
        fprintf(stderr, "error: %s: read error\n", name);
        n = -1;
    }
    fclose(f);
    if (n == 0) {
        fprintf(stderr, "error: %s is empty\n", name);
        n = -1;
    }
    return n;
}

/* ----------------------------------------------------------------- the run */

static int check_design(pci_bar_handle_t bar, uint32_t words)
{
    uint32_t id, version, mem_bytes;

    if (dev_peek(bar, REG_ID, &id))
        return -1;
    if (id != ID_VALUE) {
        fprintf(stderr, "error: ID is 0x%08" PRIx32 ", expected 0x%08x\n", id, ID_VALUE);
        if (id == 0xFFFFFFFFu)
            fprintf(stderr, "All ones suggests that no AFI is loaded in this slot, or that the "
                            "Shell timed out.\n");
        else
            fprintf(stderr, "Another AFI may be loaded in this slot.\n");
        return -1;
    }
    if (dev_peek(bar, REG_VERSION, &version) || dev_peek(bar, REG_MEM_BYTES, &mem_bytes))
        return -1;
    if (version >> 16 != VERSION_MAJOR) {
        fprintf(stderr, "error: design version %" PRIu32 ".%" PRIu32 ", this program needs %u.x\n",
                version >> 16, version & 0xFFFF, VERSION_MAJOR);
        return -1;
    }
    if (words > mem_bytes / 4) {
        fprintf(stderr, "error: the program has %" PRIu32 " bytes, the memory %" PRIu32 "\n",
                words * 4, mem_bytes);
        return -1;
    }
    return 0;
}

static int load(pci_bar_handle_t bar, const uint32_t *image, uint32_t words)
{
    uint32_t value;

    if (dev_poke(bar, REG_CONTROL, CONTROL_STOP) || dev_peek(bar, REG_CONTROL, &value))
        return -1;
    if (value != CONTROL_STOP) {
        fprintf(stderr, "error: CONTROL reads 0x%08" PRIx32 " after writing 1\n", value);
        return -1;
    }
    for (uint32_t i = 0; i < words; i++)
        if (dev_poke(bar, MEM_WINDOW + 4 * (uint64_t)i, image[i]))
            return -1;
    /* The read-back also makes sure that every write has arrived. */
    for (uint32_t i = 0; i < words; i++) {
        if (dev_peek(bar, MEM_WINDOW + 4 * (uint64_t)i, &value))
            return -1;
        if (value != image[i]) {
            fprintf(stderr, "error: memory at 0x%05" PRIx32 " reads 0x%08" PRIx32
                            ", wrote 0x%08" PRIx32 "\n", i * 4, value, image[i]);
            return -1;
        }
    }
    return 0;
}

static double now_ms(void)
{
    struct timespec t;

    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec * 1e3 + (double)t.tv_nsec / 1e6;
}

/* Returns 0 and the last STATUS, halted or not. */
static int run(pci_bar_handle_t bar, uint32_t timeout_ms, uint32_t *status)
{
    double start;
    bool late;

    if (dev_poke(bar, REG_CONTROL, CONTROL_RUN))
        return -1;
    start = now_ms();
    for (int polls = 0;; polls++) {
        late = now_ms() - start > timeout_ms;   /* before the read, so a late halt still counts */
        if (dev_peek(bar, REG_STATUS, status))
            return -1;
        if (*status == 0xFFFFFFFFu) {
            fprintf(stderr, "error: STATUS reads all ones; the Shell may have timed out\n");
            return -1;
        }
        if ((*status & ST_HALTED) || late)
            return 0;
        if (polls >= 100)
            usleep(100);
    }
}

static void print_status(uint32_t s)
{
    printf("status:   0x%02" PRIx32 "%s%s%s%s%s%s\n", s,
           s & ST_HALTED    ? " HALTED"    : "",
           s & ST_TRAPPED   ? " TRAPPED"   : "",
           s & ST_DONE      ? " DONE"      : "",
           s & ST_BUS_ERR   ? " BUS_ERR"   : "",
           s & ST_RUNNING   ? " RUNNING"   : "",
           s & ST_WR_DENIED ? " WR_DENIED" : "");
}

/* Prints the results and decides the exit code. */
static int report(pci_bar_handle_t bar, const struct options *o, uint32_t status)
{
    uint64_t cycles, retired;
    uint32_t a0, pc, value;
    int code = EXIT_GOOD;

    if (dev_peek(bar, REG_A0, &a0) || dev_peek(bar, REG_PC, &pc) ||
        dev_peek64(bar, REG_CYCLES_LO, &cycles) || dev_peek64(bar, REG_RETIRED_LO, &retired))
        return EXIT_SETUP;

    print_status(status);
    printf("a0:       %" PRId32 " (0x%08" PRIx32 ")\n", (int32_t)a0, a0);
    printf("pc:       0x%08" PRIx32 "\n", pc);
    printf("cycles:   %" PRIu64 "\n", cycles);
    printf("retired:  %" PRIu64 "\n", retired);
    if (retired)
        printf("cpi:      %.2f\n", (double)cycles / (double)retired);
    printf("time:     %.3f us at %.0f MHz\n", (double)cycles / CLOCK_MHZ, CLOCK_MHZ);

    for (uint32_t i = 0; o->have_dump && i < o->dump_words; i++) {
        uint32_t addr = o->dump_addr + 4 * i;

        if (dev_peek(bar, MEM_WINDOW + (uint64_t)addr, &value))
            return EXIT_SETUP;
        printf("mem[0x%05" PRIx32 "] = %" PRIu32 " (0x%08" PRIx32 ")\n", addr, value, value);
    }

    if (!(status & ST_HALTED)) {
        printf("FAIL: no halt within %" PRIu32 " ms\n", o->timeout_ms);
        code = EXIT_RUN;
    } else if (status != ST_GOOD) {
        printf("FAIL: the program did not end normally\n");
        code = EXIT_RUN;
    } else if (o->have_expect && a0 != o->expect_a0) {
        printf("FAIL: a0 is not %" PRId32 "\n", (int32_t)o->expect_a0);
        code = EXIT_RUN;
    } else {
        printf("PASS\n");
    }
    return code;
}

/* ------------------------------------------------------------ command line */

/* Accepts -2^31 to 2^32-1, so that A0 can be given signed or unsigned. */
static bool parse_u32(const char *s, char end, uint32_t *out, const char **rest)
{
    char *stop;
    long long v;

    errno = 0;
    v = strtoll(s, &stop, 0);
    if (stop == s || *stop != end || errno || v < INT32_MIN || v > (long long)UINT32_MAX)
        return false;
    *out = (uint32_t)v;
    if (rest)
        *rest = stop;
    return true;
}

static bool parse_args(int argc, char **argv, struct options *o)
{
    uint32_t v;

    *o = (struct options){ .timeout_ms = 5000 };
    for (int i = 1; i < argc; i++) {
        const char *a = argv[i], *arg, *colon;

        if (strncmp(a, "--", 2) != 0) {
            if (o->file)
                return false;
            o->file = a;
            continue;
        }
        if (++i == argc)
            return false;
        arg = argv[i];
        if (strcmp(a, "--slot") == 0) {
            if (!parse_u32(arg, '\0', &v, NULL) || v >= FPGA_SLOT_MAX)
                return false;
            o->slot = (int)v;
        } else if (strcmp(a, "--timeout-ms") == 0) {
            if (arg[0] == '-' || !parse_u32(arg, '\0', &o->timeout_ms, NULL))
                return false;
        } else if (strcmp(a, "--expect-a0") == 0) {
            if (!parse_u32(arg, '\0', &o->expect_a0, NULL))
                return false;
            o->have_expect = true;
        } else if (strcmp(a, "--dump") == 0) {
            if (!parse_u32(arg, ':', &o->dump_addr, &colon) ||
                !parse_u32(colon + 1, '\0', &o->dump_words, NULL) ||
                o->dump_addr % 4 != 0 || o->dump_addr >= MAX_MEM_BYTES ||
                o->dump_words > (MAX_MEM_BYTES - o->dump_addr) / 4)
                return false;
            o->have_dump = true;
        } else {
            return false;
        }
    }
    return o->file != NULL;
}

int main(int argc, char **argv)
{
    static uint32_t image[MAX_MEM_BYTES / 4];
    pci_bar_handle_t bar = PCI_BAR_HANDLE_INIT;
    struct options o;
    uint32_t status;
    int code = EXIT_SETUP;
    int words, rc;

    if (argc == 2 && strcmp(argv[1], "--help") == 0) {
        usage(stdout);
        return EXIT_GOOD;
    }
    if (!parse_args(argc, argv, &o)) {
        usage(stderr);
        return EXIT_SETUP;
    }
    words = read_image(o.file, image, MAX_MEM_BYTES / 4);
    if (words < 0)
        return EXIT_SETUP;

    rc = fpga_mgmt_init();
    if (rc) {
        fprintf(stderr, "error: fpga_mgmt_init: %s\n", fpga_mgmt_strerror(rc));
        return EXIT_SETUP;
    }
    /* No BURST_CAPABLE: write combining would merge register writes. */
    rc = fpga_pci_attach(o.slot, FPGA_APP_PF, APP_PF_BAR0, 0, &bar);
    if (rc) {
        fprintf(stderr, "error: cannot attach to slot %d: %s (is an AFI loaded? run as root?)\n",
                o.slot, fpga_mgmt_strerror(rc));
        fpga_mgmt_close();
        return EXIT_SETUP;
    }

    if (check_design(bar, (uint32_t)words) == 0) {
        printf("%s: %d words\n", o.file, words);
        if (load(bar, image, (uint32_t)words) == 0 && run(bar, o.timeout_ms, &status) == 0)
            code = report(bar, &o, status);
        /* Stop the core on every path, but only if this is our design. */
        if (dev_poke(bar, REG_CONTROL, CONTROL_STOP))
            code = EXIT_SETUP;
    }

    rc = fpga_pci_detach(bar);
    if (rc) {
        fprintf(stderr, "error: fpga_pci_detach: %s\n", fpga_mgmt_strerror(rc));
        code = EXIT_SETUP;
    }
    fpga_mgmt_close();
    return code;
}
