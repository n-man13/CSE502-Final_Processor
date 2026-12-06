ARCH?=riscv64-unknown-linux-gnu-
CC=$(ARCH)gcc
LD=$(ARCH)ld
OBJDUMP=$(ARCH)objdump
CFLAGS=-march=rv64im -mabi=lp64 -O0 -Wno-implicit-int
STRIP=$(ARCH)strip

OBJECT_FILES=test test_perf test_superscalar

.PHONY: all perf clean

all: $(OBJECT_FILES)

perf: test_perf

test_superscalar: test_superscalar.asm linker.script
	$(CC) $(CFLAGS) -march=rv64ima -x assembler -c $< -o test_superscalar.o
	$(LD) -o $@ -Tlinker.script test_superscalar.o
	$(OBJDUMP) -d $@ > $@.s

clean:
	rm -f $(OBJECT_FILES) $(patsubst %,%.o,$(OBJECT_FILES)) $(patsubst %,%.s,$(OBJECT_FILES))

%: %.c linker.script
	$(CC) $(CFLAGS) -c $<
	$(LD) -o $@ -Tlinker.script $@.o
	$(OBJDUMP) -d $@ > $@.s
