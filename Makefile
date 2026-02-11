# --- Makefile P3 (Compiladors) ---
# Autor: Dana Asaftei — 2025

CC      := gcc
CFLAGS  := -Wall -Wextra -O2
LDFLAGS := -lfl

SRC := src

.PHONY: all clean

all: compiler

compiler: $(SRC)/parser.tab.c $(SRC)/lexer.c $(SRC)/main.c \
          $(SRC)/symtab.c $(SRC)/c3a.c $(SRC)/backpatch.c
	$(CC) $(CFLAGS) -o $@ \
        $(SRC)/parser.tab.c $(SRC)/lexer.c $(SRC)/main.c \
        $(SRC)/symtab.c $(SRC)/c3a.c $(SRC)/backpatch.c $(LDFLAGS)

$(SRC)/lexer.c: $(SRC)/lexer.l $(SRC)/parser.tab.h
	flex -o $@ $<

$(SRC)/parser.tab.c $(SRC)/parser.tab.h: $(SRC)/parser.y
	bison -d -o $(SRC)/parser.tab.c $(SRC)/parser.y

clean:
	rm -f $(SRC)/parser.tab.* \
	      $(SRC)/lexer.c \
	      compiler \
	      *.c3a.txt \
	      output.c3a.txt
