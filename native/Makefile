# Lunix 4.0 "Steel Tux" - native Ndless build (TI-Nspire CX / CX II)
#
# Build (needs the Ndless SDK in PATH: nspire-gcc, nspire-as, nspire-ld,
# genzehn, make-prg):
#     make            -> lunix.tns
#     make clean
#
# PC host tests (any C99 compiler, e.g. gcc/clang/zig cc):
#     make test HOST_CC="gcc"

DEBUG = FALSE

GCC = nspire-gcc
AS  = nspire-as
LD  = nspire-ld
GENZEHN = genzehn

GCCFLAGS = -Wall -Wextra -marm -std=c99
LDFLAGS =
ZEHNFLAGS = --name "Lunix 4.0"

ifeq ($(DEBUG),FALSE)
  GCCFLAGS += -Os
else
  GCCFLAGS += -O0 -g
endif

OBJS = src/gui.o src/shell.o src/fs.o src/sha.o src/font.o src/plat_ndless.o asm/fast.o
EXE = lunix
HOST_CC ?= cc
HOST_SRC = src/gui.c src/shell.c src/fs.c src/sha.c src/font.c src/fast_c.c src/plat_host.c tests/host_tests.c

all: $(EXE).tns

src/%.o: src/%.c src/lunix.h
	$(GCC) $(GCCFLAGS) -c $< -o $@

asm/fast.o: asm/fast.S
	$(AS) -c $< -o $@

$(EXE).elf: $(OBJS)
	$(LD) $^ -o $@ $(LDFLAGS)

$(EXE).tns: $(EXE).elf
	$(GENZEHN) --input $< --output $@.zehn $(ZEHNFLAGS)
	make-prg $@.zehn $@
	rm -f $@.zehn

test:
	$(HOST_CC) -O2 -std=c99 -Wall -Wextra -DLX_HOST -Isrc $(HOST_SRC) -o lunix_host_tests
	./lunix_host_tests

clean:
	rm -f src/*.o asm/*.o $(EXE).tns $(EXE).elf $(EXE).zehn lunix_host_tests

.PHONY: all clean test
