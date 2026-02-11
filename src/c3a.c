#include "c3a.h"
#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <string.h>

#define MAX_CODE 4096
#define MAX_LINE 256

static char *code[MAX_CODE];
static int instr_count = 0;
static int temp_count  = 0;
static int label_count = 0;

static int capturing = 0;
static char **cap_lines = NULL;
static int cap_n = 0;
static int cap_cap = 0;

static FILE *c3a_out = NULL;

static void cap_push(const char *s) {
    if (cap_n == cap_cap) {
        cap_cap = cap_cap ? cap_cap * 2 : 16;
        cap_lines = realloc(cap_lines, cap_cap * sizeof(char*));
        if (!cap_lines) { perror("realloc"); exit(1); }
    }
    cap_lines[cap_n++] = strdup(s);
}

void c3a_init(FILE *out)
{
    instr_count = 0;
    temp_count  = 0;
    label_count = 0;
    c3a_out = out ? out : stdout;

    for (int i = 0; i < MAX_CODE; i++) code[i] = NULL;
}

void c3a_close(void)
{
    for (int i = 0; i < instr_count; i++) {
        free(code[i]);
        code[i] = NULL;
    }
    instr_count = 0;

    /* liberar captura si quedara algo */
    if (cap_lines) {
        for (int i = 0; i < cap_n; i++) free(cap_lines[i]);
        free(cap_lines);
    }
    cap_lines = NULL;
    cap_n = 0;
    cap_cap = 0;

    c3a_out = NULL;
}

int nextinstr(void)
{
    return instr_count + 1;
}

char *new_temp(void)
{
    char buf[32];
    snprintf(buf, sizeof(buf), "$t%02d", ++temp_count);
    return strdup(buf);
}

char *new_label(void)
{
    char buf[32];
    snprintf(buf, sizeof(buf), "L%d", ++label_count);
    return strdup(buf);
}

/* Guarda instrucción en memoria (sin imprimir) */
void emitln(const char *fmt, ...)
{
    char line[MAX_LINE];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line, sizeof(line), fmt, ap);
    va_end(ap);

    if (capturing) {
        cap_push(line);
        return;
    }

    if (instr_count >= MAX_CODE) {
        fprintf(stderr, "Error: MAX_CODE alcanzado\n");
        exit(1);
    }

    code[instr_count] = strdup(line);
    if (!code[instr_count]) { perror("strdup"); exit(1); }

    instr_count++;
}

/* Compatibilidad: recorta \n y delega a emitln */
void emit(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);

    char line[MAX_LINE];
    vsnprintf(line, sizeof(line), fmt, ap);

    va_end(ap);

    size_t n = strlen(line);
    while (n > 0 && (line[n-1] == '\n' || line[n-1] == '\r')) {
        line[--n] = '\0';
    }

    emitln("%s", line);
}

void c3a_patch_goto(int instr, int target)
{
    if (instr <= 0 || instr > instr_count) return;

    char *line = code[instr - 1];
    if (!line) return;

    char *p = strchr(line, '_');
    if (!p) return;

    char buf[MAX_LINE];

    int pos = (int)(p - line);
    strncpy(buf, line, pos);
    buf[pos] = '\0';

    char tbuf[32];
    snprintf(tbuf, sizeof(tbuf), "%d", target);

    strncat(buf, tbuf, sizeof(buf) - strlen(buf) - 1);
    strncat(buf, p + 1, sizeof(buf) - strlen(buf) - 1);

    free(code[instr - 1]);
    code[instr - 1] = strdup(buf);
}

void c3a_print_all(void)
{
    FILE *out = c3a_out ? c3a_out : stdout;
    for (int i = 0; i < instr_count; i++) {
        fprintf(out, "%d: %s\n", i + 1, code[i] ? code[i] : "");
    }
}

/* Captura para unrolling */

void c3a_begin_capture(void)
{
    capturing = 1;

    if (cap_lines) {
        for (int i = 0; i < cap_n; i++) free(cap_lines[i]);
        free(cap_lines);
    }
    cap_lines = NULL;
    cap_n = 0;
    cap_cap = 0;
}

char **c3a_end_capture(int *nlines)
{
    capturing = 0;
    if (nlines) *nlines = cap_n;

    char **res = cap_lines;

    cap_lines = NULL;  
    cap_n = 0;
    cap_cap = 0;

    return res;
}

void c3a_free_capture(char **lines, int nlines)
{
    if (!lines) return;
    for (int i = 0; i < nlines; i++) free(lines[i]);
    free(lines);
}
