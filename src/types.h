#ifndef TYPES_H
#define TYPES_H

typedef enum {
    TYPE_INT,
    TYPE_FLOAT
} BaseType;

typedef struct {
    BaseType base;   /* int o float */
    int is_array;    /* 0 = variable simple, 1 = array */
    int array_size;  /* tamaño del array si is_array = 1, si no 0 */
} Type;



static inline Type make_simple_type(BaseType b) {
    Type t;
    t.base = b;
    t.is_array = 0;
    t.array_size = 0;
    return t;
}

static inline Type make_array_type(BaseType b, int size) {
    Type t;
    t.base = b;
    t.is_array = 1;
    t.array_size = size;
    return t;
}

#endif
