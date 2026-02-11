#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "symtab.h"
#include "c3a.h"

int yyparse(void);
extern FILE *yyin;

int main(int argc, char *argv[])
{
    FILE *out = NULL;
    char outname[256];

    if (argc > 2) {
        fprintf(stderr, "Uso: %s [fichero_entrada]\n", argv[0]);
        return EXIT_FAILURE;
    }

    /* Entrada*/
    if (argc == 2) {
        yyin = fopen(argv[1], "r");
        if (!yyin) {
            perror("No se puede abrir el fichero de entrada");
            return EXIT_FAILURE;
        }

        /* nombre salida: <entrada>.c3a.txt */
        snprintf(outname, sizeof(outname), "%s.c3a.txt", argv[1]);
        out = fopen(outname, "w");
        if (!out) {
            perror("No se puede crear el fichero de salida");
            return EXIT_FAILURE;
        }
    } else {
        yyin = stdin;
        out = fopen("output.c3a.txt", "w");
        if (!out) {
            perror("No se puede crear output.c3a.txt");
            return EXIT_FAILURE;
        }
    }

    /* Inicializaciones */
    symtab_init();

    c3a_init(out);

    int result = yyparse();

    if (result == 0) {
        c3a_print_all();
        fprintf(stderr, "Análisis completado sin errores de sintaxis.\n");
    } else {
        fprintf(stderr, "Se encontraron errores durante el análisis.\n");
    }

    symtab_free();
    fclose(out);

    return (result == 0) ? EXIT_SUCCESS : EXIT_FAILURE;
}
