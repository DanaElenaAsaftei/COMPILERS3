%option noyywrap
%option yylineno

%x COMMENT

%{
#include "parser.tab.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int yycolumn = 1;
%}

/* ===== DEFINICIONES ===== */

DIGIT       [0-9]
INT         {DIGIT}+
EXP         [eE][+-]?{INT}
FLOAT       ({INT}"."{INT}+{EXP}?|"."{INT}+{EXP}?|{INT}{EXP})
ID          [a-zA-Z_][a-zA-Z0-9_]*
WHITESPACE  [ \t\r]+

%%



{WHITESPACE} {
    yycolumn += yyleng;
}

\n+ {
    yycolumn = 1;
}




"//".* {
    yycolumn += yyleng;
}


"/*" {
    BEGIN(COMMENT);
}

<COMMENT>{
    "*/" {
        BEGIN(INITIAL);
    }
    \n {
        yycolumn = 1;
    }
    . {
        yycolumn++;
    }
}



"int"   { yycolumn += yyleng; return INT; }
"float" { yycolumn += yyleng; return FLOAT; }
"repeat" { yycolumn += yyleng; return REPEAT; }
"do"    { yycolumn += yyleng; return DO; }
"done"  { yycolumn += yyleng; return DONE; }
"and"   { yycolumn += yyleng; return AND; }
"or"    { yycolumn += yyleng; return OR; }
"not"   { yycolumn += yyleng; return NOT; }
"if"    { yycolumn += yyleng; return IF; }
"then"  { yycolumn += yyleng; return THEN; }
"fi"    { yycolumn += yyleng; return FI; }
"else"  { yycolumn += yyleng; return ELSE; }
"while" { yycolumn += yyleng; return WHILE; }
"until" { yycolumn += yyleng; return UNTIL; }
"break" { yycolumn += yyleng; return BREAK; }
"true"  { yycolumn += yyleng; return TRUE; }
"false" { yycolumn += yyleng; return FALSE; }
"for"   { yycolumn += yyleng; return FOR; }
"in"    { yycolumn += yyleng; return IN; }
".."    { yycolumn += yyleng; return DOTDOT; }
"switch"  { yycolumn += yyleng; return SWITCH; }
"case"    { yycolumn += yyleng; return CASE; }
"default" { yycolumn += yyleng; return DEFAULT; }
"fswitch" { yycolumn += yyleng; return FSWITCH; }
":"       { yycolumn += yyleng; return ':'; }


"<="    { yycolumn += yyleng; return LE; }
">="    { yycolumn += yyleng; return GE; }
"<>"    { yycolumn += yyleng; return NE; }
"<"     { yycolumn += yyleng; return LT; }
">"     { yycolumn += yyleng; return GT; }
"="     { yycolumn += yyleng; return EQ; }



":="    { yycolumn += yyleng; return ASSIGN; }
"**"    { yycolumn += yyleng; return POW; }

"+"     { yycolumn += yyleng; return '+'; }
"-"     { yycolumn += yyleng; return '-'; }
"*"     { yycolumn += yyleng; return '*'; }
"/"     { yycolumn += yyleng; return '/'; }
"%"     { yycolumn += yyleng; return '%'; }

"("     { yycolumn += yyleng; return '('; }
")"     { yycolumn += yyleng; return ')'; }
"["     { yycolumn += yyleng; return '['; }
"]"     { yycolumn += yyleng; return ']'; }
","     { yycolumn += yyleng; return ','; }
";"     { yycolumn += yyleng; return ';'; }



{FLOAT} {
    yycolumn += yyleng;
    yylval.fval = atof(yytext);
    return FLOAT_LITERAL;
}

{INT} {
    yycolumn += yyleng;
    yylval.ival = atoi(yytext);
    return INT_LITERAL;
}


{ID} {
    yycolumn += yyleng;
    yylval.sval = strdup(yytext);
    return ID;
}



. {
    fprintf(stderr,
            "Error léxico en línea %d, columna %d: carácter inesperado '%s'\n",
            yylineno, yycolumn, yytext);
    yycolumn += yyleng;
}

%%

