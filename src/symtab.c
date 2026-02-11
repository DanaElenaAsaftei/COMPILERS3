#include "symtab.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#define SYMTAB_INITIAL_CAP 64

static Symbol *table = NULL;
static int sym_count = 0;
static int sym_cap   = 0;

void symtab_init(void)
{
    sym_cap = SYMTAB_INITIAL_CAP;
    sym_count = 0;
    table = (Symbol *)malloc(sym_cap * sizeof(Symbol));
    if (!table) {
        fprintf(stderr, "Error: no se pudo reservar memoria para la tabla de símbolos\n");
        exit(EXIT_FAILURE);
    }
}

void symtab_free(void)
{
    if (!table) return;

    for (int i = 0; i < sym_count; ++i) {
        free(table[i].name);
    }
    free(table);
    table = NULL;
    sym_count = 0;
    sym_cap = 0;
}

/* Busca índice interno del símbolo, o -1 si no existe */
static int symtab_find_index(const char *name)
{
    for (int i = 0; i < sym_count; ++i) {
        if (strcmp(table[i].name, name) == 0) {
            return i;
        }
    }
    return -1;
}

Symbol *symtab_lookup(const char *name)
{
    int idx = symtab_find_index(name);
    if (idx >= 0) return &table[idx];
    return NULL;
}

int symtab_insert(const char *name, Type type)
{
    if (!table) {
        symtab_init();
    }

    if (symtab_find_index(name) >= 0) {
        return -1;
    }

    if (sym_count == sym_cap) {
        sym_cap *= 2;
        Symbol *newtab = (Symbol *)realloc(table, sym_cap * sizeof(Symbol));
        if (!newtab) {
            fprintf(stderr, "Error: realloc falló en symtab_insert\n");
            exit(EXIT_FAILURE);
        }
        table = newtab;
    }

    table[sym_count].name = strdup(name);
    table[sym_count].type = type;
    table[sym_count].initialized = 0;

    sym_count++;

    return 0;
}
