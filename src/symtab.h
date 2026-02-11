#ifndef SYMTAB_H
#define SYMTAB_H

#include "types.h"

typedef struct {
    char *name;   /* nombre del identificador */
    Type type;    /* tipo (int/float, array o no) */
    int initialized; /* 0 = no inicializada, 1 = inicializada (asignada) */
} Symbol;

void symtab_init(void);
void symtab_free(void);

int symtab_insert(const char *name, Type type);

/* Buscar símbolo: devuelve puntero o NULL si no existe */
Symbol *symtab_lookup(const char *name);

#endif 
