#include "backpatch.h"
#include <stdlib.h>

extern void c3a_patch_goto(int instr, int target);

List makelist(int instr)
{
    List n = (List)malloc(sizeof(struct IntList));
    if (!n) return NULL;
    n->instr = instr;
    n->next = NULL;
    return n;
}

List merge(List a, List b)
{
    if (!a) return b;
    List p = a;
    while (p->next) p = p->next;
    p->next = b;
    return a;
}

void free_list(List l)
{
    while (l) {
        List nxt = l->next;
        free(l);
        l = nxt;
    }
}

void backpatch(List l, int target)
{
    for (List p = l; p; p = p->next) {
        c3a_patch_goto(p->instr, target);
    }
}
