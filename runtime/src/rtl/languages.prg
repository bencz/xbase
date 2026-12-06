// The languages of the runtime's texts, which SET LANGUAGE TO selects (English until then): the names of the days and
// of the months (CDoW(), CMonth()), the descriptions of the errors the runtime raises, WAIT's prompt, READ's and
// MemoEdit()'s scoreboard, the default error handler's options, DIR's header, the texts of REPORT FORM and LABEL FORM,
// the answers to a yes or no question; NationMsg() gives them by Clipper's numbers.
#include "error.ch"
#include "language.ch"
#include "set.ch"

// The parts of the texts NationMsg() gives, by Clipper's numbers from 1 (0: blanks as wide as the insert mode's text).
#define NATION_PARTS { LANG_DIR_HEADER, LANG_SAMPLES, LANG_PAGE_NO, LANG_SUBTOTAL, LANG_SUBSUBTOTAL, LANG_TOTAL, ;
                       LANG_INSERT, 0, LANG_BAD_DATE, LANG_RANGE, LANG_RANGE_TO, LANG_YES_NO, LANG_BAD_EXPR }

// __LanguageTexts( cId ): the texts of the language cId (upper case: "EN", "PT", "ES") in the parts language.ch
// numbers, NIL for a language the runtime does not have. Each call makes them anew: the runtime keeps the current
// language's (__LanguageCurrent()).
FUNCTION __LanguageTexts( cId )
   SWITCH cId
   CASE "EN"
      RETURN { "EN", ;
         { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }, ;
         { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", ;
           "November", "December" }, ;
         { EG_ARG => "Argument error", EG_BOUND => "Bound error", EG_STROVERFLOW => "String overflow", ;
           EG_NUMOVERFLOW => "Numeric overflow", EG_ZERODIV => "Zero divisor", EG_NUMERR => "Numeric error", ;
           EG_SYNTAX => "Syntax error", EG_COMPLEXITY => "Operation too complex", EG_MEM => "Memory low", ;
           EG_NOFUNC => "Undefined function", EG_NOMETHOD => "No exported method", ;
           EG_NOVAR => "Variable does not exist", EG_NOALIAS => "Alias does not exist", ;
           EG_NOVARMETHOD => "No exported variable", EG_BADALIAS => "Illegal characters in alias", ;
           EG_DUPALIAS => "Alias already in use", EG_CREATE => "Create error", EG_OPEN => "Open error", ;
           EG_CLOSE => "Close error", EG_READ => "Read error", EG_WRITE => "Write error", EG_PRINT => "Print error", ;
           EG_UNSUPPORTED => "Operation not supported", EG_LIMIT => "Limit exceeded", ;
           EG_CORRUPTION => "Corruption detected", EG_DATATYPE => "Data type error", ;
           EG_DATAWIDTH => "Data width error", EG_NOTABLE => "Workarea not in use", ;
           EG_NOORDER => "Workarea not indexed", EG_SHARED => "Exclusive required", EG_UNLOCKED => "Lock required", ;
           EG_READONLY => "Write not allowed", EG_APPENDLOCK => "Append lock failed", EG_LOCK => "Lock Failure" }, ;
         { EG_NOMETHOD => { 41 => "Scope violation (hidden)", 42 => "Scope violation (protected)" } }, ;
         "Press any key to continue...", "Ins", "Invalid date", "Range: ", "<insert>", ;
         "Abort Edit? (Y/N)", "Y", { "Quit", "Retry", "Default" }, ;
         "Database Files    # Records    Last Update     Size", "Do you want more samples?", "Page No.", ;
         "** Subtotal **", "* Subsubtotal *", "*** Total ***", " - ", "Y/N", "N", "INVALID EXPRESSION" }
   CASE "PT"
      RETURN { "PT", ;
         { "Domingo", "Segunda-feira", "Terça-feira", "Quarta-feira", "Quinta-feira", "Sexta-feira", "Sábado" }, ;
         { "Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho", "Agosto", "Setembro", "Outubro", ;
           "Novembro", "Dezembro" }, ;
         { EG_ARG => "Erro de argumento", EG_BOUND => "Erro de limite", EG_STROVERFLOW => "Estouro de string", ;
           EG_NUMOVERFLOW => "Estouro numérico", EG_ZERODIV => "Divisão por zero", EG_NUMERR => "Erro numérico", ;
           EG_SYNTAX => "Erro de sintaxe", EG_COMPLEXITY => "Operação complexa demais", ;
           EG_MEM => "Memória insuficiente", EG_NOFUNC => "Função não definida", ;
           EG_NOMETHOD => "Método não exportado", EG_NOVAR => "Variável não existe", EG_NOALIAS => "Alias não existe", ;
           EG_NOVARMETHOD => "Variável não exportada", EG_BADALIAS => "Caracteres inválidos no alias", ;
           EG_DUPALIAS => "Alias já em uso", EG_CREATE => "Erro de criação", EG_OPEN => "Erro de abertura", ;
           EG_CLOSE => "Erro de fechamento", EG_READ => "Erro de leitura", EG_WRITE => "Erro de gravação", ;
           EG_PRINT => "Erro de impressão", EG_UNSUPPORTED => "Operação não suportada", EG_LIMIT => "Limite excedido", ;
           EG_CORRUPTION => "Corrupção detectada", EG_DATATYPE => "Erro de tipo de dado", ;
           EG_DATAWIDTH => "Erro de tamanho de dado", EG_NOTABLE => "Área de trabalho não está em uso", ;
           EG_NOORDER => "Área de trabalho sem índice", EG_SHARED => "Uso exclusivo necessário", ;
           EG_UNLOCKED => "Bloqueio necessário", EG_READONLY => "Gravação não permitida", ;
           EG_APPENDLOCK => "Falha no bloqueio para inclusão", EG_LOCK => "Falha de bloqueio" }, ;
         { EG_NOMETHOD => { 41 => "Violação de escopo (oculto)", 42 => "Violação de escopo (protegido)" } }, ;
         "Pressione uma tecla para continuar...", "Ins", "Data inválida", "Faixa: ", "<insere>", ;
         "Abandona? (S/N)", "S", { "Sair", "Repetir", "Padrão" }, ;
         "Bancos de dados # Registros    Atualização  Tamanho", "Deseja mais amostras?", "Página", ;
         "** Subtotal **", "* Subsubtotal *", "*** Total ***", " a ", "S/N", "N", "EXPRESSÃO INVÁLIDA" }
   CASE "ES"
      RETURN { "ES", ;
         { "Domingo", "Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado" }, ;
         { "Enero", "Febrero", "Marzo", "Abril", "Mayo", "Junio", "Julio", "Agosto", "Septiembre", "Octubre", ;
           "Noviembre", "Diciembre" }, ;
         { EG_ARG => "Error de argumento", EG_BOUND => "Error de límite", ;
           EG_STROVERFLOW => "Desbordamiento de cadena", EG_NUMOVERFLOW => "Desbordamiento numérico", ;
           EG_ZERODIV => "División por cero", EG_NUMERR => "Error numérico", EG_SYNTAX => "Error de sintaxis", ;
           EG_COMPLEXITY => "Operación demasiado compleja", EG_MEM => "Memoria insuficiente", ;
           EG_NOFUNC => "Función no definida", EG_NOMETHOD => "Método no exportado", ;
           EG_NOVAR => "La variable no existe", EG_NOALIAS => "El alias no existe", ;
           EG_NOVARMETHOD => "Variable no exportada", EG_BADALIAS => "Caracteres no válidos en el alias", ;
           EG_DUPALIAS => "El alias ya está en uso", EG_CREATE => "Error de creación", EG_OPEN => "Error de apertura", ;
           EG_CLOSE => "Error de cierre", EG_READ => "Error de lectura", EG_WRITE => "Error de escritura", ;
           EG_PRINT => "Error de impresión", EG_UNSUPPORTED => "Operación no soportada", ;
           EG_LIMIT => "Límite excedido", EG_CORRUPTION => "Corrupción detectada", ;
           EG_DATATYPE => "Error de tipo de dato", EG_DATAWIDTH => "Error de ancho de dato", ;
           EG_NOTABLE => "Área de trabajo no en uso", EG_NOORDER => "Área de trabajo sin índice", ;
           EG_SHARED => "Se requiere uso exclusivo", EG_UNLOCKED => "Se requiere bloqueo", ;
           EG_READONLY => "Escritura no permitida", EG_APPENDLOCK => "Falló el bloqueo para añadir", ;
           EG_LOCK => "Falló el bloqueo" }, ;
         { EG_NOMETHOD => { 41 => "Violación de ámbito (oculto)", 42 => "Violación de ámbito (protegido)" } }, ;
         "Pulse una tecla para continuar...", "Ins", "Fecha no válida", "Rango: ", "<inserta>", ;
         "¿Abandona? (S/N)", "S", { "Salir", "Reintentar", "Omitir" }, ;
         "Bases de datos  # Registros    Actualizado   Tamaño", "¿Desea más muestras?", "Página", ;
         "** Subtotal **", "* Subsubtotal *", "*** Total ***", " a ", "S/N", "N", "EXPRESIÓN NO VÁLIDA" }
   ENDSWITCH
RETURN NIL

// NationMsg( nMessage ): the current language's text of Clipper's number nMessage (its integer part, 1 to 13): DIR's
// header, LABEL FORM's question, REPORT FORM's texts, READ's scoreboard, the answers to a yes or no question, an
// invalid expression's text; "" for another number or a value that is none, "Invalid argument" (Clipper's) without one.
FUNCTION NationMsg( nMessage )
   LOCAL aParts := NATION_PARTS, aTexts
   IF PCount() == 0
      RETURN "Invalid argument"
   ENDIF
   IF ValType( nMessage ) != "N" .OR. ( nMessage := Int( nMessage ) ) < 1 .OR. nMessage > Len( aParts )
      RETURN ""
   ENDIF
   aTexts := __LanguageCurrent()
RETURN IIf( aParts[ nMessage ] == 0, Space( Len( aTexts[ LANG_INSERT ] ) ), aTexts[ aParts[ nMessage ] ] )

// IsAffirm( cAnswer ), IsNegative( cAnswer ): whether the answer's first character is the current language's key for
// yes (for no), in either case; .F. for a value that is not a text.
FUNCTION IsAffirm( cAnswer )
RETURN Answers( cAnswer, LANG_YES )

FUNCTION IsNegative( cAnswer )
RETURN Answers( cAnswer, LANG_NO )

STATIC FUNCTION Answers( cAnswer, nPart )
RETURN ValType( cAnswer ) $ "CM" .AND. Upper( Left( cAnswer, 1 ) ) == Upper( __LanguageCurrent()[ nPart ] )

// _NatMsgVer(), _NatSortVer(): the names of the national texts and of the order of text (Clipper's modules' versions):
// "NATMSGS" and the language's name, "NATSORT" and the codepage's.
FUNCTION _NatMsgVer()
RETURN "NATMSGS " + __LanguageCurrent()[ LANG_ID ]

FUNCTION _NatSortVer()
RETURN "NATSORT " + Set( _SET_CODEPAGE )
