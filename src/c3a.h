#ifndef C3A_H
#define C3A_H

#include <stdio.h>

/* Inicializa el módulo indicando fichero de salida */
void c3a_init(FILE *out);

/* Libera recursos internos */
void c3a_close(void);

/* Próxima instrucción (1..) */
int nextinstr(void);

/* Emite instrucción (se almacena; NO imprime en el momento) */
void emitln(const char *fmt, ...);

/* Compatibilidad */
void emit(const char *fmt, ...);

/* Temporales / etiquetas */
char *new_temp(void);
char *new_label(void);

/* Parcheo para backpatch */
void c3a_patch_goto(int instr, int target);

/* Imprime TODO el 3AC ya parcheado */
void c3a_print_all(void);

/* Captura (unrolling)*/
void c3a_begin_capture(void);
char **c3a_end_capture(int *nlines);
void c3a_free_capture(char **lines, int nlines);

#endif
