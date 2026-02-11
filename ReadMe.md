# Pràctica 3 – Compiladors

Objectiu
L’objectiu d’aquesta pràctica és ampliar el compilador desenvolupat amb Flex i Bison
afegint sentències de control, expressions booleanes, optimitzacions bàsiques
i la generació de codi intermedi (3AC) amb tècniques de backpatching.

Funcionalitats implementades

Expressions i assignacions
- Expressions aritmètiques amb `+ - * / % **`
- Tipus `int` i `float`
- Assignacions `:=`
- *Constant folding* per expressions aritmètiques i relacionals amb literals

Control de flux
- `if`, `if-else`
- `while` amb `break`
- `do-until`
- `repeat n do ... done`
- `for id in rang do ... done`
  - Unrolling automàtic quan `n ≤ 5`
  - For normal per rangs grans o dinàmics

Expressions booleanes
- Relacionals: `< <= > >= = <>`
- Operadors lògics: `and`, `or`, `not`
- Literals `true` i `false`
- *Short-circuit evaluation*

Switch
Sintaxi:
```c
switch (expr)
case valor_constant:
  llista_sentencies
  break;
default:
  llista_sentencies
  break;
fswitch

- Estructura del projecte (fitxers)

lexer.l : Analitzador lèxic (Flex). S’encarrega de: Reconèixer tokens (int, float, if, while, repeat, for, switch, case, default, break, etc.),reconèixer literals (INT_LITERAL, FLOAT_LITERAL), identificadors (ID) i operadors (:=, .., <=, <>, etc.), gestionar comentaris (// i /* ... */), mantenir yylineno i yycolumn per a missatges d’error.

parser.y : Analitzador sintàctic i semàntic (Bison).Implementa: La gramàtica del llenguatge, comprovacions semàntiques (tipus, arrays, identificadors no declarats, etc.) ,generació de codi intermedi 3AC, gestió de salts i llistes pendents amb backpatching, optimitzacions: constant folding i unrolling en for.

types.h: Definició de tipus del llenguatge. Inclou: Tipus base (TYPE_INT, TYPE_FLOAT), estructures per descriure tipus simples i arrays,funcions auxiliars (ex.: crear tipus simples / arrays).

symtab.h / symtab.c: Taula de símbols. S’encarrega de: Inserir variables i comprovar redeclaracions, consultar símbols (lookup) per validar usos, emmagatzemar informació de tipus, si és array, mida, etc.

c3a.h / c3a.c:Generador de codi intermedi (3AC). Funcionalitats: emitln(...): emet instruccions numerades (1: ...) , nextinstr(): retorna el número de la següent instrucció ,new_temp(): genera temporals ($t01, $t02, ...), captura de codi (c3a_begin_capture, c3a_end_capture) per implementar unrolling


backpatch.h / backpatch.c : Estructures i funcions de backpatching. Implementa: List: llista d’instruccions pendents (ex.: GOTO _) ,makelist(i): crea una llista amb la instrucció i, merge(a,b): concatena dues llistes, backpatch(list, target): substitueix _ per target a totes les instruccions pendents.

- Compilació

Per compilar-ho tot:

make


Això genera l’executable:

./compiler

Execució
Compilar un fitxer d’entrada
./compiler test_final.txt
La sortida del 3AC es genera en un fitxer .txt 


Neteja

Per esborrar fitxers generats:

make clean

El clean elimina: compiler, fitxers generats per Bison (parser.tab.*), fitxer generat per Flex (lexer.c),fitxers de sortida del compilador (*.txt, si està configurat així al Makefile)

Tests

test_final.txt: test complet amb tots els conceptes (if/else, while/break, do-until, repeat, for unrolled/normal, switch).

test_extra1.txt: test complet amb booleans complexos, folding i switch dins de while.

test_extra2.txt: test complet amb múltiples booleans, dos breaks i combinacions de bucles.