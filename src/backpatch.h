#ifndef BACKPATCH_H
#define BACKPATCH_H

typedef struct IntList {
    int instr;               // número de instrucción a parchear (1,2,3,...)
    struct IntList *next;
} *List;

List makelist(int instr);
List merge(List a, List b);
void free_list(List l);

void backpatch(List l, int target);

#endif
