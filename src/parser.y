/* parser.y — Pràctica 2 Compiladors */

%code requires {
  #include "types.h"
  #include "symtab.h"
  #include "backpatch.h"

  typedef struct {
      Type   type;
      int    is_const;
      long   ival;
      double fval;
      char  *place;
      Symbol *sym;
  } ExprAttr;

  typedef struct {
      List truelist;
      List falselist;
  } BoolAttr;

  typedef struct {
      int instr;
  } Marker;

  typedef struct {
      List nextlist;
  } StmtAttr;

  typedef struct {
      ExprAttr lo;
      ExprAttr hi;
  } RangeAttr;
}



%{

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "types.h"
#include "symtab.h"
#define ARRAY_BASE 25
#include "c3a.h"
#include "backpatch.h"

int yylex(void);
void yyerror(const char *s);

extern int yylineno;
extern int yycolumn;


static char *repeat_n = NULL;     /* número de iteraciones */
static char *repeat_i = NULL;     /* contador */
static int   repeat_begin = 0;    /* instr del inicio del cuerpo */
static List  repeat_skip = NULL;  /* salto si n <= 0 */
#define MAX_LOOP_NEST 32
static int loop_depth = 0;
static List break_stack[MAX_LOOP_NEST];

/* Error semántico */
static void sem_error(const char *msg, const char *name)
{
    if (name)
        fprintf(stderr,
                "Error semántico en línea %d, columna %d: %s '%s'\n",
                yylineno, yycolumn, msg, name);
    else
        fprintf(stderr,
                "Error semántico en línea %d, columna %d: %s\n",
                yylineno, yycolumn, msg);
}

static void push_loop(void) {
    if (loop_depth >= MAX_LOOP_NEST) {
        sem_error("Demasiados bucles anidados", NULL);
    }
    break_stack[loop_depth++] = NULL;
}

static List pop_loop(void) {
    return break_stack[--loop_depth];
}

static void add_break(List l) {
    break_stack[loop_depth - 1] =
        merge(break_stack[loop_depth - 1], l);
}


/* Tipo actual de declaración */
static Type current_decl_type;

/* Promoción de tipos */
static Type promoted_type(Type a, Type b)
{
    Type t;
    t.is_array = 0;
    t.array_size = 0;

    if (a.base == TYPE_FLOAT || b.base == TYPE_FLOAT)
        t.base = TYPE_FLOAT;
    else
        t.base = TYPE_INT;

    return t;
}

  #define UNROLL_LIMIT 5

  static int  for_do_unroll = 0;
  static long for_lo = 0, for_hi = 0;

  static int  for_unroll_body_is_simple = 1;

#define MAX_SWITCH_NEST 32
static int  switch_depth = 0;
static List switch_break_stack[MAX_SWITCH_NEST];
static List switch_nextcheck_stack[MAX_SWITCH_NEST];
static char *switch_op_stack[MAX_SWITCH_NEST];
static Type  switch_type_stack[MAX_SWITCH_NEST];

static void push_switch(const char *op, Type t) {
    if (switch_depth >= MAX_SWITCH_NEST) sem_error("Demasiados switch anidados", NULL);
    switch_break_stack[switch_depth] = NULL;
    switch_nextcheck_stack[switch_depth] = NULL;
    switch_op_stack[switch_depth] = strdup(op);
    switch_type_stack[switch_depth] = t;
    switch_depth++;
}

static void add_switch_break(List l) {
    switch_break_stack[switch_depth - 1] =
        merge(switch_break_stack[switch_depth - 1], l);
}

static List pop_switch_breaks(void) {
    return switch_break_stack[--switch_depth];
}

static List *cur_switch_nextcheck(void) {
    return &switch_nextcheck_stack[switch_depth - 1];
}

static const char *cur_switch_op(void) {
    return switch_op_stack[switch_depth - 1];
}

static Type cur_switch_type(void) {
    return switch_type_stack[switch_depth - 1];
}

static void pop_switch_cleanup(void) {
    free(switch_op_stack[switch_depth]);
    switch_op_stack[switch_depth] = NULL;
}



%}


/* UNION */

%union {
    int      ival;
    double   fval;
    char    *sval;
    ExprAttr expr;
    BoolAttr bool;
    Marker mark;
    StmtAttr stmt;
    RangeAttr range;

}

%code {
    #include "c3a.h"


    /* Convierte un ExprAttr en un string para usar como operando C3A.
    - Si es constante -> pone el literal (ej. "3" o "5.0")
    - Si no -> usa e->place (nombre de variable o temporal) */
    static void format_operand(const ExprAttr *e, char *buf, size_t n)
    {
        if (!e->is_const) {
            if (e->place) {
                snprintf(buf, n, "%s", e->place);
            } else {
                snprintf(buf, n, "0");
            }
        } else {
            if (e->type.base == TYPE_INT) {
                snprintf(buf, n, "%ld", e->ival);
            } else { /* float */
                snprintf(buf, n, "%g", e->fval);
            }
        }
    }


    static void make_invalid_expr(ExprAttr *e, Type t)
    {
        e->type = t;      
        e->is_const = 0;
        e->ival = 0;
        e->fval = 0.0;
        e->place = NULL;  
        e->sym = NULL;
    }

    static int expr_is_invalid(const ExprAttr *e)
    {
        return (!e->is_const && e->place == NULL);
    }


    /* Helper para inicializar un ExprAttr constante entero */
    static void make_const_int(ExprAttr *e, long v)
    {
        e->type = make_simple_type(TYPE_INT);
        e->is_const = 1;
        e->ival = v;
        e->fval = (double)v;
        e->place = NULL;
        e->sym = NULL;
    }

    /* Helper para inicializar un ExprAttr constante float */
    static void make_const_float(ExprAttr *e, double v)
    {
        e->type = make_simple_type(TYPE_FLOAT);
        e->is_const = 1;
        e->fval = v;
        e->ival = (long)v;
        e->place = NULL;
        e->sym = NULL;
    }

    /* Generación genérica de operaciones aritméticas binarias (+, -, *, /). */
    static void gen_arith_binary(ExprAttr *res,
                                const ExprAttr *left,
                                const ExprAttr *right,
                                const char *opI,
                                const char *opF)
    {
        /* Si algún operando es inválido, propagar invalidez y NO emitir */
        if (expr_is_invalid(left) || expr_is_invalid(right)) {
            make_invalid_expr(res, promoted_type(left->type, right->type));
            return;
        }

        if (left->type.is_array || right->type.is_array) {
            sem_error("Operación aritmética sobre array", NULL);
        }

        Type rtype = promoted_type(left->type, right->type);
        res->type = rtype;

        if (left->is_const && right->is_const) {
            res->is_const = 1;
            double lv = (left->type.base == TYPE_FLOAT) ? left->fval : (double)left->ival;
            double rv = (right->type.base == TYPE_FLOAT) ? right->fval : (double)right->ival;
            double rf;

            if (strcmp(opI, "ADDI") == 0)       rf = lv + rv;
            else if (strcmp(opI, "SUBI") == 0)  rf = lv - rv;
            else if (strcmp(opI, "MULI") == 0)  rf = lv * rv;
            else if (strcmp(opI, "DIVI") == 0)  rf = lv / rv;
            else                                rf = 0.0;

            if (rtype.base == TYPE_INT) make_const_int(res, (long)rf);
            else                        make_const_float(res, rf);
            return;
        }

        res->is_const = 0;
        res->ival = 0;
        res->fval = 0.0;
        res->place = NULL;
        res->sym = NULL;

        char lbuf[64], rbuf[64];
        format_operand(left, lbuf, sizeof(lbuf));
        format_operand(right, rbuf, sizeof(rbuf));

        if (rtype.base == TYPE_FLOAT) {
            if (left->type.base == TYPE_INT && !left->is_const) {
                char *t = new_temp();
                emitln("%s := I2F %s", t, lbuf);
                snprintf(lbuf, sizeof(lbuf), "%s", t);
            }
            if (right->type.base == TYPE_INT && !right->is_const) {
                char *t = new_temp();
                emitln("%s := I2F %s", t, rbuf);
                snprintf(rbuf, sizeof(rbuf), "%s", t);
            }
        }

        char *tres = new_temp();
        res->place = tres;

        const char *op = (rtype.base == TYPE_INT) ? opI : opF;
        emitln("%s := %s %s %s", tres, lbuf, op, rbuf);
    }

    /* Generación de potencia base ** exp (exp entero) */
    static void gen_power(ExprAttr *res,
                          const ExprAttr *base,
                          const ExprAttr *exp)
    {
        /* Si base o exp son inválidos, propagar y NO emitir */
        if (expr_is_invalid(base) || expr_is_invalid(exp)) {
            make_invalid_expr(res, make_simple_type(base->type.base));
            return;
        }

        if (base->type.is_array || exp->type.is_array) {
            sem_error("Operación ** sobre array", NULL);
        }

        if (exp->type.base != TYPE_INT) {
            sem_error("El exponente de ** debe ser entero", NULL);
        }

        res->type = make_simple_type(base->type.base);

        if (base->is_const && exp->is_const) {
            res->is_const = 1;

            if (base->type.base == TYPE_INT) {
                long r = 1;
                for (long i = 0; i < exp->ival; i++) r *= base->ival;
                make_const_int(res, r);
            } else {
                double r = 1.0;
                for (long i = 0; i < exp->ival; i++) r *= base->fval;
                make_const_float(res, r);
            }
            return;
        }

        res->is_const = 0;
        res->ival = 0;
        res->fval = 0.0;
        res->sym  = NULL;

        char basebuf[64], expbuf[64];
        format_operand(base, basebuf, sizeof(basebuf));
        format_operand(exp, expbuf, sizeof(expbuf));

        char *tres = new_temp();
        char *tidx = new_temp();
        char *L = new_label();

        if (base->type.base == TYPE_INT) emitln("%s := 1", tres);
        else                             emitln("%s := 1.0", tres);

        emitln("%s := 0", tidx);

        emitln("%s:", L);

        if (base->type.base == TYPE_INT)
            emitln("%s := %s MULI %s", tres, tres, basebuf);
        else
            emitln("%s := %s MULF %s", tres, tres, basebuf);

        emitln("%s := %s ADDI 1", tidx, tidx);

        emitln("IF %s LTI %s GOTO %s", tidx, expbuf, L);

        res->place = tres;
    }

static RangeAttr for_range;
static List for_falselist = NULL;
static List for_truelist = NULL;
static int for_cond_label;


static int is_const_number(const ExprAttr *e) {
    return e->is_const && !e->type.is_array &&
           (e->type.base == TYPE_INT || e->type.base == TYPE_FLOAT);
}

static double const_as_double(const ExprAttr *e) {
    return (e->type.base == TYPE_FLOAT) ? e->fval : (double)e->ival;
}

/* Devuelve 1 si la relación es verdadera, 0 si es falsa */
static int eval_relop(int op_token, const ExprAttr *a, const ExprAttr *b) {
    double av = const_as_double(a);
    double bv = const_as_double(b);

    switch (op_token) {
        case LT: return av <  bv;
        case LE: return av <= bv;
        case GT: return av >  bv;
        case GE: return av >= bv;
        case EQ: return av == bv;
        case NE: return av != bv;
        default: return 0;
    }
}



} /* fin %code */


/*  Tokens  */

%token INT
%token FLOAT
%token REPEAT
%token DO
%token DONE

%token ASSIGN      /* := */
%token POW         /* ** */

%token <sval> ID
%token <ival> INT_LITERAL
%token <fval> FLOAT_LITERAL

%token LT LE GT GE EQ NE
%token AND OR NOT
%token IF THEN FI
%token ELSE
%token WHILE 
%token UNTIL
%token BREAK
%token TRUE FALSE
%token FOR IN
%token DOTDOT

%token SWITCH CASE DEFAULT FSWITCH







%type <expr> expr add_expr mul_expr pow_expr unary_expr primary lvalue
%type <bool> bool_rel
%type <mark> M
%type <bool> bool_expr bool_or bool_and bool_not
%type <stmt> stmt stmt_list if_stmt repeat_stmt
%type <stmt> while_stmt do_until_stmt break_stmt
%type <stmt> N
%type <range> range
%type <stmt> for_stmt
%type <stmt> switch_stmt case_list case_block default_block
%type <expr> const_value








%start program

%%

program
  : stmt_list
    {
      backpatch($1.nextlist, nextinstr());
    }
  ;



stmt_list
  : stmt_list M stmt
    {
      backpatch($1.nextlist, $2.instr);
      $$.nextlist = $3.nextlist;
    }
  | stmt
    {
      $$.nextlist = $1.nextlist;
    }
  | /* vacío */
    {
      $$.nextlist = NULL;
    }
  ;





stmt
  : decl_stmt   { $$.nextlist = NULL; }
  | assign_stmt { $$.nextlist = NULL; }
  | expr_stmt   { $$.nextlist = NULL; }
  | do_until_stmt { $$.nextlist = $1.nextlist; }
  | if_stmt     { if (for_do_unroll) for_unroll_body_is_simple = 0; $$.nextlist = $1.nextlist; }
  | while_stmt  { if (for_do_unroll) for_unroll_body_is_simple = 0; $$.nextlist = $1.nextlist; }
  | repeat_stmt { if (for_do_unroll) for_unroll_body_is_simple = 0; $$.nextlist = $1.nextlist; }
  | for_stmt    { if (for_do_unroll) for_unroll_body_is_simple = 0; $$.nextlist = $1.nextlist; }
  | break_stmt  { if (for_do_unroll) for_unroll_body_is_simple = 0; $$.nextlist = $1.nextlist; }
  | switch_stmt { $$.nextlist = $1.nextlist; }
;




decl_stmt
    : type id_list ';'
    ;

type
    : INT   { current_decl_type = make_simple_type(TYPE_INT); }
    | FLOAT { current_decl_type = make_simple_type(TYPE_FLOAT); }
    ;

id_list
    : id_decl
    | id_list ',' id_decl
    ;

id_decl
    : ID
      {
          Type t = current_decl_type;
          if (symtab_insert($1, t) == -1) sem_error("Identificador redeclarado", $1);
          free($1);
      }
    | ID '[' INT_LITERAL ']'
      {
          if ($3 <= 0) {
              sem_error("Tamaño de array no válido", $1);
          } else {
              Type t = make_array_type(current_decl_type.base, $3);
              if (symtab_insert($1, t) == -1) sem_error("Identificador redeclarado", $1);
          }
          free($1);
      }
    ;

/*  Asignaciones  */

assign_stmt
  : lvalue ASSIGN expr ';'
    {
        if ($3.type.is_array) {
            sem_error("No se puede asignar un array completo", NULL);
        }

        if (!$1.sym) {
            if ($1.place) free($1.place);
        } else {

            BaseType lt = $1.type.base;
            BaseType rt = $3.type.base;

            if (lt == TYPE_INT && rt == TYPE_FLOAT) {
                sem_error("No se puede asignar un valor float a una variable int", NULL);
            }

            int is_array_lvalue = $1.sym->type.is_array && $1.place != NULL;

            /* RHS inválida => no emitir asignación */
            if (!$3.is_const && $3.place == NULL) {
                if ($1.place) free($1.place);
            } else {

                char rhsbuf[64];
                format_operand(&$3, rhsbuf, sizeof(rhsbuf));

                if ((lt == TYPE_INT && rt == TYPE_FLOAT) || $3.type.is_array) {
                    /* no emit */
                } else if (!is_array_lvalue) {
                    if (lt == TYPE_FLOAT && rt == TYPE_INT && !$3.is_const) {
                        char *t = new_temp();
                        emitln("%s := I2F %s", t, rhsbuf);
                        emitln("%s := %s", $1.sym->name, t);
                    } else {
                        emitln("%s := %s", $1.sym->name, rhsbuf);
                    }
                } else {
                    if (lt == TYPE_FLOAT && rt == TYPE_INT && !$3.is_const) {
                        char *t = new_temp();
                        emitln("%s := I2F %s", t, rhsbuf);
                        emit("%s[%s] := %s", $1.sym->name, $1.place, t);
                    } else {
                        emitln("%s[%s] := %s", $1.sym->name, $1.place, rhsbuf);
                    }
                }

                $1.sym->initialized = 1;
                if ($1.place) free($1.place);
            }
        }
    }
  ;

lvalue
    : ID
      {
          Symbol *s = symtab_lookup($1);

          $$.is_const = 0;
          $$.ival = 0;
          $$.fval = 0.0;
          $$.place = NULL;
          $$.sym = NULL;
          $$.type = make_simple_type(TYPE_INT);

          if (!s) {
              sem_error("Identificador no declarado", $1);
          } else if (s->type.is_array) {
              sem_error("Uso de array sin índice", $1);
          } else {
              $$.type = s->type;
              $$.sym = s;
          }

          free($1);
      }
    | ID '[' expr ']'
      {
          Symbol *s = symtab_lookup($1);

          $$.sym = NULL;
          $$.place = NULL;
          $$.is_const = 0;
          $$.ival = 0;
          $$.fval = 0.0;
          $$.type = make_simple_type(TYPE_INT);

          if (!s) {
              sem_error("Identificador no declarado", $1);
              free($1);
          } else if (!s->type.is_array) {
              sem_error("Identificador no es un array", $1);
              free($1);
          } else if ($3.type.is_array || $3.type.base != TYPE_INT) {
              sem_error("Índice de array no entero", NULL);
              free($1);
          } else {
              $$.sym = s;
              $$.type = make_simple_type(s->type.base);

              char idxbuf[64];
              format_operand(&$3, idxbuf, sizeof(idxbuf));

              char idx2[64];
              if ($3.is_const) {
                  snprintf(idx2, sizeof(idx2), "%ld", $3.ival + ARRAY_BASE);
              } else {
                  char *tidx = new_temp();
                  emitln("%s := %s ADDI %d", tidx, idxbuf, ARRAY_BASE);
                  snprintf(idx2, sizeof(idx2), "%s", tidx);
              }

              $$.place = strdup(idx2);
              free($1);
          }
      }
    ;

/*  Bucle repeat */

repeat_stmt
  : REPEAT expr
    {
      if ($2.type.is_array || $2.type.base != TYPE_INT) {
          sem_error("La expresión del repeat debe ser un entero", NULL);
      }

      char ebuf[64];
      format_operand(&$2, ebuf, sizeof(ebuf));

      repeat_n = new_temp();
      emitln("%s := %s", repeat_n, ebuf);

      /* si n > 0 -> entrar al cuerpo */
      int enter = nextinstr();
      emitln("IF %s GTI 0 GOTO _", repeat_n);
      List repeat_enter = makelist(enter);

      /* si no (n <= 0) -> salir */
      int j = nextinstr();
      emitln("GOTO _");
      repeat_skip = makelist(j);

      repeat_i = new_temp();
      emitln("%s := 0", repeat_i);

      repeat_begin = nextinstr();
      backpatch(repeat_enter, repeat_begin);

      push_loop();
    }
    DO stmt_list DONE
    {
      backpatch($5.nextlist, nextinstr());

      emitln("%s := %s ADDI 1", repeat_i, repeat_i);
      emitln("IF %s LTI %s GOTO %d", repeat_i, repeat_n, repeat_begin);

      List breaks = pop_loop();

      /* salir del bucle por n<=0 o por break */
      $$.nextlist = merge(repeat_skip, breaks);

      /* reset globals */
      repeat_skip = NULL;
      repeat_n = NULL;
      repeat_i = NULL;
    }
  ;




/*  Sentencia expresión (imprimir) */
expr_stmt
    : expr ';'
      {
          if ($1.type.is_array) {
              sem_error("No se puede imprimir un array completo", NULL);
          }
          else if (!$1.is_const && $1.place == NULL) {
              /* Expresión inválida: no emitimos nada */
          }
          else {
              char op[64];
              format_operand(&$1, op, sizeof(op));

              emitln("PARAM %s", op);

              if ($1.type.base == TYPE_INT) emitln("CALL PUTI, 1");
              else                          emitln("CALL PUTF, 1");
          }
      }
    ;


/* Expresiones */

expr
    : add_expr
      {
          $$.type    = $1.type;
          $$.is_const = $1.is_const;
          $$.ival    = $1.ival;
          $$.fval    = $1.fval;
          $$.place   = $1.place;
          $$.sym     = $1.sym;
      }
    ;

add_expr
    : add_expr '+' mul_expr { gen_arith_binary(&$$, &$1, &$3, "ADDI", "ADDF"); }
    | add_expr '-' mul_expr { gen_arith_binary(&$$, &$1, &$3, "SUBI", "SUBF"); }
    | mul_expr
      {
          $$.type    = $1.type;
          $$.is_const = $1.is_const;
          $$.ival    = $1.ival;
          $$.fval    = $1.fval;
          $$.place   = $1.place;
          $$.sym     = $1.sym;
      }
    ;

mul_expr
    : mul_expr '*' pow_expr { gen_arith_binary(&$$, &$1, &$3, "MULI", "MULF"); }
    | mul_expr '/' pow_expr { gen_arith_binary(&$$, &$1, &$3, "DIVI", "DIVF"); }
    | mul_expr '%' pow_expr
      {
          if ($1.type.is_array || $3.type.is_array) {
              sem_error("Operación aritmética sobre array", NULL);
              make_const_int(&$$, 0);
          }
          else if ($1.type.base != TYPE_INT || $3.type.base != TYPE_INT) {
              sem_error("Operador % requiere operandos enteros", NULL);
              make_invalid_expr(&$$, make_simple_type(TYPE_INT));

          }
          else {
              if ($1.is_const && $3.is_const) {
                  make_const_int(&$$, $1.ival % $3.ival);
              } else {
                  $$.type = make_simple_type(TYPE_INT);
                  $$.is_const = 0;
                  $$.ival = 0;
                  $$.fval = 0.0;
                  $$.sym  = NULL;

                  char lbuf[64], rbuf[64];
                  format_operand(&$1, lbuf, sizeof(lbuf));
                  format_operand(&$3, rbuf, sizeof(rbuf));

                  char *t = new_temp();
                  $$.place = t;
                  emitln("%s := %s MODI %s", t, lbuf, rbuf);
              }
          }
      }
    | pow_expr
      {
          $$.type    = $1.type;
          $$.is_const = $1.is_const;
          $$.ival    = $1.ival;
          $$.fval    = $1.fval;
          $$.place   = $1.place;
          $$.sym     = $1.sym;
      }
    ;

pow_expr
    : unary_expr
      {
          $$.type    = $1.type;
          $$.is_const = $1.is_const;
          $$.ival    = $1.ival;
          $$.fval    = $1.fval;
          $$.place   = $1.place;
          $$.sym     = $1.sym;
      }
    | unary_expr POW pow_expr
      {
          gen_power(&$$, &$1, &$3);
      }
    ;

unary_expr
    : '+' unary_expr
      {
          $$.type    = $2.type;
          $$.is_const = $2.is_const;
          $$.ival    = $2.ival;
          $$.fval    = $2.fval;
          $$.place   = $2.place;
          $$.sym     = $2.sym;
      }
    | '-' unary_expr
      {
          if ($2.is_const) {
              $$.type = $2.type;
              $$.is_const = 1;
              if ($2.type.base == TYPE_INT) make_const_int(&$$, -$2.ival);
              else                          make_const_float(&$$, -$2.fval);
          } else {
              ExprAttr zero;
              if ($2.type.base == TYPE_INT) make_const_int(&zero, 0);
              else                          make_const_float(&zero, 0.0);
              gen_arith_binary(&$$, &zero, &$2, "SUBI", "SUBF");
          }
      }
    | primary
      {
          $$.type    = $1.type;
          $$.is_const = $1.is_const;
          $$.ival    = $1.ival;
          $$.fval    = $1.fval;
          $$.place   = $1.place;
          $$.sym     = $1.sym;
      }
    ;

primary
    : INT_LITERAL  { make_const_int(&$$, $1); }
    | FLOAT_LITERAL{ make_const_float(&$$, $1); }
    | ID
      {
          Symbol *s = symtab_lookup($1);

          if (!s) {
              sem_error("Identificador no declarado", $1);
              make_const_int(&$$, 0);
              free($1);
          }
        else if (s->type.is_array) {
            sem_error("Uso de array sin índice", $1);

            /* IMPORTANT: mantenim el tipus ARRAY */
            $$.type = s->type;          
            $$.is_const = 0;
            $$.ival = 0;
            $$.fval = 0.0;
            $$.place = NULL;            
            $$.sym = NULL;

            free($1);
        }

        else if (s->initialized == 0) {
            sem_error("Uso de variable no inicializada", $1);
            make_invalid_expr(&$$, make_simple_type(s->type.base));
            free($1);
        }

          else {
              $$.type = s->type;
              $$.is_const = 0;
              $$.ival = 0;
              $$.fval = 0.0;
              $$.place = $1;
              $$.sym = NULL;
          }
      }
    | ID '[' expr ']'
      {
          Symbol *s = symtab_lookup($1);

          make_const_int(&$$, 0);
          $$.sym = NULL;

          if (!s) {
              sem_error("Identificador no declarado", $1);
              free($1);
          }
          else if (!s->type.is_array) {
              sem_error("Identificador no es un array", $1);
              free($1);
          }
          else if (s->initialized == 0) {
            sem_error("Uso de variable no inicializada", $1);
            make_invalid_expr(&$$, make_simple_type(s->type.base));
            free($1);
          }

          else if ($3.type.is_array || $3.type.base != TYPE_INT) {
              sem_error("Índice de array no entero", NULL);
              if (s->type.base == TYPE_INT) make_const_int(&$$, 0);
              else                          make_const_float(&$$, 0.0);
              free($1);
          }
          else {
              $$.type = make_simple_type(s->type.base);
              $$.is_const = 0;
              $$.ival = 0;
              $$.fval = 0.0;

              char idxbuf[64];
              format_operand(&$3, idxbuf, sizeof(idxbuf));

              char idx2[64];
              if ($3.is_const) {
                  snprintf(idx2, sizeof(idx2), "%ld", $3.ival + ARRAY_BASE);
              } else {
                  char *tidx = new_temp();
                  emitln("%s := %s ADDI %d", tidx, idxbuf, ARRAY_BASE);
                  snprintf(idx2, sizeof(idx2), "%s", tidx);
              }

              char *t = new_temp();
              emitln("%s := %s[%s]", t, $1, idx2);

              $$.place = t;
              free($1);
          }
      }
    | '(' expr ')'
      {
          $$.type     = $2.type;
          $$.is_const = $2.is_const;
          $$.ival     = $2.ival;
          $$.fval     = $2.fval;
          $$.place    = $2.place;
          $$.sym      = $2.sym;
      }
    ;

bool_rel
  : expr LT expr
    {
      if (is_const_number(&$1) && is_const_number(&$3)) {
          int res = eval_relop(LT, &$1, &$3);
          int j = nextinstr();
          emitln("GOTO _");
          $$.truelist  = res ? makelist(j) : NULL;
          $$.falselist = res ? NULL : makelist(j);
      } else {
          char l[64], r[64];
          format_operand(&$1, l, sizeof(l));
          format_operand(&$3, r, sizeof(r));

          int i1 = nextinstr();
          emitln("IF %s LTI %s GOTO _", l, r);
          int i2 = nextinstr();
          emitln("GOTO _");

          $$.truelist  = makelist(i1);
          $$.falselist = makelist(i2);
      }
    }

  | expr LE expr
    {
      if (is_const_number(&$1) && is_const_number(&$3)) {
          int res = eval_relop(LE, &$1, &$3);
          int j = nextinstr();
          emitln("GOTO _");
          $$.truelist  = res ? makelist(j) : NULL;
          $$.falselist = res ? NULL : makelist(j);
      } else {
          char l[64], r[64];
          format_operand(&$1, l, sizeof(l));
          format_operand(&$3, r, sizeof(r));

          int i1 = nextinstr();
          emitln("IF %s LEI %s GOTO _", l, r);
          int i2 = nextinstr();
          emitln("GOTO _");

          $$.truelist  = makelist(i1);
          $$.falselist = makelist(i2);
      }
    }

  | expr GT expr
    {
      if (is_const_number(&$1) && is_const_number(&$3)) {
          int res = eval_relop(GT, &$1, &$3);
          int j = nextinstr();
          emitln("GOTO _");
          $$.truelist  = res ? makelist(j) : NULL;
          $$.falselist = res ? NULL : makelist(j);
      } else {
          char l[64], r[64];
          format_operand(&$1, l, sizeof(l));
          format_operand(&$3, r, sizeof(r));

          int i1 = nextinstr();
          emitln("IF %s GTI %s GOTO _", l, r);
          int i2 = nextinstr();
          emitln("GOTO _");

          $$.truelist  = makelist(i1);
          $$.falselist = makelist(i2);
      }
    }

  | expr GE expr
    {
      if (is_const_number(&$1) && is_const_number(&$3)) {
          int res = eval_relop(GE, &$1, &$3);
          int j = nextinstr();
          emitln("GOTO _");
          $$.truelist  = res ? makelist(j) : NULL;
          $$.falselist = res ? NULL : makelist(j);
      } else {
          char l[64], r[64];
          format_operand(&$1, l, sizeof(l));
          format_operand(&$3, r, sizeof(r));

          int i1 = nextinstr();
          emitln("IF %s GEI %s GOTO _", l, r);
          int i2 = nextinstr();
          emitln("GOTO _");

          $$.truelist  = makelist(i1);
          $$.falselist = makelist(i2);
      }
    }

| expr EQ expr
  {
    if (is_const_number(&$1) && is_const_number(&$3)) {

        int res;
        if ($1.type.base == TYPE_INT && $3.type.base == TYPE_INT) {
            res = ($1.ival == $3.ival);
        } else {
            double a = ($1.type.base == TYPE_FLOAT) ? $1.fval : (double)$1.ival;
            double b = ($3.type.base == TYPE_FLOAT) ? $3.fval : (double)$3.ival;
            res = (a == b);
        }

        int j = nextinstr();
        emitln("GOTO _");

        if (res) { $$.truelist = makelist(j); $$.falselist = NULL; }
        else     { $$.truelist = NULL;       $$.falselist = makelist(j); }

    } else {
        char l[64], r[64];
        format_operand(&$1, l, sizeof(l));
        format_operand(&$3, r, sizeof(r));

        int i1 = nextinstr();
        emitln("IF %s EQI %s GOTO _", l, r);
        int i2 = nextinstr();
        emitln("GOTO _");

        $$.truelist  = makelist(i1);
        $$.falselist = makelist(i2);
    }
  }


  | expr NE expr
    {
      if (is_const_number(&$1) && is_const_number(&$3)) {
          int res = eval_relop(NE, &$1, &$3);
          int j = nextinstr();
          emitln("GOTO _");
          $$.truelist  = res ? makelist(j) : NULL;
          $$.falselist = res ? NULL : makelist(j);
      } else {
          char l[64], r[64];
          format_operand(&$1, l, sizeof(l));
          format_operand(&$3, r, sizeof(r));

          int i1 = nextinstr();
          emitln("IF %s NEI %s GOTO _", l, r);
          int i2 = nextinstr();
          emitln("GOTO _");

          $$.truelist  = makelist(i1);
          $$.falselist = makelist(i2);
      }
    }
  ;


M
  : /* vacío */
    {
      $$.instr = nextinstr();
    }
  ;

bool_expr
    : bool_or
    ;

    bool_or
    : bool_or OR M bool_and
        {
        /* curtcircuit de OR:
            si el primero es falso, evalúas el segundo */
        backpatch($1.falselist, $3.instr);
        $$.truelist  = merge($1.truelist, $4.truelist);
        $$.falselist = $4.falselist;
        }
    | bool_and
        { $$ = $1; }
    ;

    bool_and
    : bool_and AND M bool_not
        {
        /* curtcircuit de AND:
            si el primero es verdadero, evalúas el segundo */
        backpatch($1.truelist, $3.instr);
        $$.truelist  = $4.truelist;
        $$.falselist = merge($1.falselist, $4.falselist);
        }
    | bool_not
        { $$ = $1; }
    ;

    bool_not
      : NOT bool_not
        { $$.truelist = $2.falselist; $$.falselist = $2.truelist; }
      | '(' bool_expr ')'
        { $$ = $2; }
      | TRUE
        {
          int i = nextinstr();
          emitln("GOTO _");
          $$.truelist  = makelist(i);
          $$.falselist = NULL;
        }
      | FALSE
        {
          int i = nextinstr();
          emitln("GOTO _");
          $$.truelist  = NULL;
          $$.falselist = makelist(i);
        }
      | bool_rel
        { $$ = $1; }
      ;


if_stmt
  : IF bool_expr THEN M stmt_list M FI
    {
      /* true -> entra al THEN */
      backpatch($2.truelist, $4.instr);

      /* false -> salta al final del IF (después del then) */
      backpatch($2.falselist, $6.instr);

      /* lo pendiente dentro del THEN también cae al final del IF */
      backpatch($5.nextlist, $6.instr);

      $$.nextlist = NULL;
    }
    | IF bool_expr THEN M stmt_list N ELSE M stmt_list M FI
  {
    backpatch($2.truelist, $4.instr);  /* entra al THEN */
    backpatch($2.falselist, $8.instr); /* entra al ELSE */

    /* salir del THEN salta al final del IF */
    backpatch($6.nextlist, $10.instr);

    /* pendientes internos del THEN/ELSE van al final del IF */
    backpatch($5.nextlist, $10.instr);
    backpatch($9.nextlist, $10.instr);

    $$.nextlist = NULL;
  }
;



N
  : /* vacío */
    {
      int i = nextinstr();
      emitln("GOTO _");
      $$.nextlist = makelist(i);
    }
  ;

while_stmt
  : WHILE M
    {
      push_loop();
    }
    bool_expr DO M stmt_list DONE
    {
      backpatch($4.truelist, $6.instr);
      emitln("GOTO %d", $2.instr);

      List breaks = pop_loop();
      $$.nextlist = merge(
          merge($4.falselist, $7.nextlist),
          breaks
      );
    }
  ;


do_until_stmt
  : DO M
    {
      push_loop();
    }
    stmt_list UNTIL M bool_expr
    {
      backpatch($4.nextlist, $6.instr);
      backpatch($7.falselist, $2.instr);

      List breaks = pop_loop();
      $$.nextlist = merge($7.truelist, breaks);
    }
  ;


break_stmt
  : BREAK ';'
    {
      if (loop_depth == 0) {
          sem_error("break fuera de un bucle", NULL);
          $$.nextlist = NULL;
      } else {
          int i = nextinstr();
          emitln("GOTO _");

          List br = makelist(i);
          add_break(br);

          $$.nextlist = NULL;
      }
    }
  ;

range
  : expr DOTDOT expr
    {
      if ($1.type.is_array || $1.type.base != TYPE_INT)
          sem_error("El límite inferior del rango debe ser entero", NULL);
      if ($3.type.is_array || $3.type.base != TYPE_INT)
          sem_error("El límite superior del rango debe ser entero", NULL);

      $$.lo = $1;
      $$.hi = $3;
    }
  ;


for_stmt
  : FOR ID
    {
      Type t = make_simple_type(TYPE_INT);
      if (symtab_insert($2, t) == -1)
          sem_error("Identificador redeclarado en for", $2);
    }
    IN range
    {
      for_range = $5;

      for_do_unroll = 0;
      for_unroll_body_is_simple = 1;

      if ($5.lo.is_const && $5.hi.is_const &&
          !$5.lo.type.is_array && !$5.hi.type.is_array &&
          $5.lo.type.base == TYPE_INT && $5.hi.type.base == TYPE_INT) {

          for_lo = $5.lo.ival;
          for_hi = $5.hi.ival;

          long n = for_hi - for_lo + 1;
          if (n > 0 && n <= UNROLL_LIMIT) {
              for_do_unroll = 1;
          }
      }

      if (!for_do_unroll) {
          char lo_op[64];
          format_operand(&for_range.lo, lo_op, sizeof(lo_op));
          emitln("%s := %s", $2, lo_op);

          Symbol *s = symtab_lookup($2);
          if (s) s->initialized = 1;

          push_loop();
      }
    }
    M DO
    {
      if (for_do_unroll) {
          Symbol *s = symtab_lookup($2);
          if (s) s->initialized = 1;

          c3a_begin_capture();
      } else {
          for_cond_label = $7.instr;

          char hi_op[64];
          format_operand(&for_range.hi, hi_op, sizeof(hi_op));

          int it = nextinstr();
          emitln("IF %s LEI %s GOTO _", $2, hi_op);
          for_truelist = makelist(it);

          int jf = nextinstr();
          emitln("GOTO _");
          for_falselist = makelist(jf);
      }
    }
    M stmt_list DONE
    {
      if (for_do_unroll && for_unroll_body_is_simple) {

          int nlines = 0;
          char **lines = c3a_end_capture(&nlines);

          long n = for_hi - for_lo + 1;

          for (long k = 0; k < n; k++) {
              emitln("%s := %ld", $2, for_lo + k);

              Symbol *s = symtab_lookup($2);
              if (s) s->initialized = 1;

              for (int i = 0; i < nlines; i++) {
                  emitln("%s", lines[i]);
              }
          }

          c3a_free_capture(lines, nlines);
          $$.nextlist = NULL;

      } else {

          if (for_do_unroll) {
              /* cerramos y descartamos captura */
              int dump = 0;
              char **lines = c3a_end_capture(&dump);
              c3a_free_capture(lines, dump);
          }

          backpatch(for_truelist, $10.instr);
          backpatch($11.nextlist, nextinstr());

          emitln("%s := %s ADDI 1", $2, $2);
          emitln("GOTO %d", for_cond_label);

          List breaks = pop_loop();

          $$.nextlist = merge(for_falselist, breaks);
          for_falselist = NULL;
          for_truelist = NULL;
      }

      free($2);
    }
  ;

const_value
  : INT_LITERAL
    {
      $$.type = make_simple_type(TYPE_INT);
      $$.is_const = 1;
      $$.ival = $1;
      $$.place = NULL;
      $$.sym = NULL;
    }
  | FLOAT_LITERAL
    {
      $$.type = make_simple_type(TYPE_FLOAT);
      $$.is_const = 1;
      $$.fval = $1;
      $$.place = NULL;
      $$.sym = NULL;
    }
  ;

switch_stmt
  : SWITCH '(' expr ')' 
    {
      /* no arrays como condición */
      if ($3.type.is_array) sem_error("switch no acepta arrays", NULL);

      /* guardar operando del switch en string (temp/ID/literal) */
      char op[64];
      format_operand(&$3, op, sizeof(op));

      /* tipo del switch (para comparar con case) */
      Type t = $3.type;
      push_switch(op, t);

      /* nextcheck inicialmente apunta al primer case-test */
      *cur_switch_nextcheck() = NULL;
    }
    case_list
    default_block
    FSWITCH
    {
      /* final del switch: parchear todos los breaks aquí */
      int end = nextinstr();
      List brks = pop_switch_breaks();
      backpatch(brks, end);
      free_list(brks);

      /* cleanup del op */
      pop_switch_cleanup();

      $$.nextlist = NULL;
    }
  ;
case_list
  : case_list case_block
  | case_block
  ;

case_block
  : CASE const_value ':'
    {
      /* tipo compatible con el switch */
      Type st = cur_switch_type();
      if (st.base != $2.type.base) {
        sem_error("Tipo del case no coincide con el tipo del switch", NULL);
      }

      if (*cur_switch_nextcheck()) {
        backpatch(*cur_switch_nextcheck(), nextinstr());
        free_list(*cur_switch_nextcheck());
        *cur_switch_nextcheck() = NULL;
      }

      const char *sw = cur_switch_op();

      char cv[64];
      format_operand(&$2, cv, sizeof(cv));

      /* test del case */
      int it = nextinstr();
      if (st.base == TYPE_INT)
        emitln("IF %s EQI %s GOTO _", sw, cv);
      else
        emitln("IF %s EQF %s GOTO _", sw, cv);

      List tr = makelist(it);

      int jf = nextinstr();
      emitln("GOTO _");
      *cur_switch_nextcheck() = makelist(jf);

      /* inicio real del cuerpo del case */
      int body = nextinstr();
      backpatch(tr, body);
      free_list(tr);
    }
    stmt_list
    BREAK ';'
    {
      /* break del switch */
      int j = nextinstr();
      emitln("GOTO _");
      add_switch_break(makelist(j));

      /* cualquier nextlist interna del stmt_list cae aquí */
      backpatch($5.nextlist, nextinstr());
      free_list($5.nextlist);
    }
  ;
  
default_block
  : DEFAULT ':' 
    {
      if (*cur_switch_nextcheck()) {
        backpatch(*cur_switch_nextcheck(), nextinstr());
        free_list(*cur_switch_nextcheck());
        *cur_switch_nextcheck() = NULL;
      }
    }
    stmt_list
    BREAK ';'
    {
      int j = nextinstr();
      emitln("GOTO _");
      add_switch_break(makelist(j));

      backpatch($4.nextlist, nextinstr());
      free_list($4.nextlist);
    }
  ;



%%

void yyerror(const char *s)
{
    fprintf(stderr,
            "Error sintáctico en línea %d, columna %d: %s\n",
            yylineno, yycolumn, s);
}