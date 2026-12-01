// Expressions, by precedence level from assignment down to primaries.
#include "parser/Parser.h"

namespace xb {

ExprPtr Parser::parseExpr() { return parseAssign(); }

ExprPtr Parser::parseAssign() {
  ExprPtr lhs = parseOr();
  BinOp op = BinOp::Add;
  bool compound = true;
  switch (cur().kind) {
  case Tok::Assign: compound = false; break;
  case Tok::PlusEq: op = BinOp::Add; break;
  case Tok::MinusEq: op = BinOp::Sub; break;
  case Tok::MulEq: op = BinOp::Mul; break;
  case Tok::DivEq: op = BinOp::Div; break;
  case Tok::ModEq: op = BinOp::Mod; break;
  case Tok::PowEq: op = BinOp::Pow; break;
  case Tok::AndEq: op = BinOp::BitAnd; break;
  case Tok::OrEq: op = BinOp::BitOr; break;
  case Tok::XorEq: op = BinOp::BitXor; break;
  case Tok::ShlEq: op = BinOp::Shl; break;
  case Tok::ShrEq: op = BinOp::Shr; break;
  default: return lhs;
  }
  SourceLoc loc = cur().loc;
  advance();
  if (!isLvalue(*lhs)) diag_.error(lhs->loc, "invalid assignment target");
  ExprPtr rhs = parseAssign(); // right associative
  auto a = std::make_unique<AssignExpr>(loc, std::move(lhs), std::move(rhs));
  a->compound = compound;
  a->op = op;
  return a;
}

ExprPtr Parser::parseOr() {
  ExprPtr lhs = parseAnd();
  while (at(Tok::Or)) {
    SourceLoc loc = cur().loc;
    advance();
    lhs = std::make_unique<LogicExpr>(loc, ExprKind::Or, std::move(lhs), parseAnd());
  }
  return lhs;
}

ExprPtr Parser::parseAnd() {
  ExprPtr lhs = parseNot();
  while (at(Tok::And)) {
    SourceLoc loc = cur().loc;
    advance();
    lhs = std::make_unique<LogicExpr>(loc, ExprKind::And, std::move(lhs), parseNot());
  }
  return lhs;
}

ExprPtr Parser::parseNot() {
  if (!at(Tok::Not)) return parseBinary(0);
  SourceLoc loc = cur().loc;
  if (!enterExpr()) return std::make_unique<NilExpr>(loc);
  advance();
  ExprPtr e = std::make_unique<UnaryExpr>(loc, UnOp::Not, parseNot());
  --exprDepth_;
  return e;
}

namespace {

struct BinaryToken {
  Tok tok;
  BinOp op;
};

// The binary operators below .NOT., one precedence level per row from the
// lowest, each level left-associative. The bit operators sit where C has
// them: | below ^^ below & below the comparisons, the shifts between the
// comparisons and + -.
const std::vector<std::vector<BinaryToken>> &binaryLevels() {
  static const std::vector<std::vector<BinaryToken>> levels = {
      {{Tok::Pipe, BinOp::BitOr}},
      {{Tok::BitXor, BinOp::BitXor}},
      {{Tok::Amp, BinOp::BitAnd}},
      {{Tok::Eq, BinOp::Eq}, {Tok::ExactEq, BinOp::ExactEq}, {Tok::NotEq, BinOp::NotEq}},
      {{Tok::Lt, BinOp::Lt}, {Tok::Le, BinOp::Le}, {Tok::Gt, BinOp::Gt}, {Tok::Ge, BinOp::Ge},
       {Tok::Dollar, BinOp::In}},
      {{Tok::Shl, BinOp::Shl}, {Tok::Shr, BinOp::Shr}},
      {{Tok::Plus, BinOp::Add}, {Tok::Minus, BinOp::Sub}},
      {{Tok::Star, BinOp::Mul}, {Tok::Slash, BinOp::Div}, {Tok::Percent, BinOp::Mod}},
      {{Tok::Power, BinOp::Pow}},
  };
  return levels;
}

} // namespace

ExprPtr Parser::parseBinary(size_t level) {
  const auto &levels = binaryLevels();
  if (level == levels.size()) return parseUnary();
  ExprPtr lhs = parseBinary(level + 1);
  for (;;) {
    const BinaryToken *found = nullptr;
    for (const BinaryToken &bt : levels[level])
      if (at(bt.tok)) found = &bt;
    if (!found) return lhs;
    SourceLoc loc = cur().loc;
    advance();
    lhs = std::make_unique<BinaryExpr>(loc, found->op, std::move(lhs), parseBinary(level + 1));
  }
}

// One more level of expression nesting (each nested expression and each
// prefix operator passes through parseUnary or parseNot once per level); at
// the limit the rest of the statement is skipped.
bool Parser::enterExpr() {
  if (exprDepth_ == kMaxExprNesting) {
    tooDeep("expression", kMaxExprNesting);
    skipToEndOfStmt();
    return false;
  }
  ++exprDepth_;
  return true;
}

bool Parser::atAwait() const { return isAwaitOperator(cur(), &ahead(), &ahead(2)); }

ExprPtr Parser::parseUnary() {
  SourceLoc loc = cur().loc;
  if (!enterExpr()) return std::make_unique<NilExpr>(loc);
  ExprPtr e;
  if (accept(Tok::Minus)) {
    e = std::make_unique<UnaryExpr>(loc, UnOp::Neg, parseUnary());
  } else if (accept(Tok::Plus)) {
    e = std::make_unique<UnaryExpr>(loc, UnOp::Plus, parseUnary());
  } else if (accept(Tok::Tilde)) {
    e = std::make_unique<UnaryExpr>(loc, UnOp::BitNot, parseUnary());
  } else if (atAwait()) { // AWAIT operand (AWAIT( ... ) stays a call of a function Await(), as YIELD( ... ))
    advance();
    e = std::make_unique<AwaitExpr>(loc, parseUnary());
  } else if (at(Tok::Inc) || at(Tok::Dec)) {
    bool inc = at(Tok::Inc);
    advance();
    ExprPtr t = parseUnary();
    if (!isLvalue(*t)) diag_.error(t->loc, "invalid operand for ++/--");
    e = std::make_unique<IncDecExpr>(loc, inc, true, std::move(t));
  } else {
    e = parsePostfix();
  }
  --exprDepth_;
  return e;
}

ExprPtr Parser::parsePostfix() {
  ExprPtr e = parsePrimary();
  while (true) {
    if (accept(Tok::LBracket)) { // a[i], a[i, j] == a[i][j]
      do {
        SourceLoc loc = cur().loc;
        e = std::make_unique<IndexExpr>(loc, std::move(e), parseExpr());
      } while (accept(Tok::Comma));
      expect(Tok::RBracket, "']'");
    } else if (at(Tok::Colon)) { // o:message, o:message( args ), o:&name
      SourceLoc loc = cur().loc;
      advance();
      if (!at(Tok::Ident) && !atMacroName() && !atMacroParen()) {
        expect(Tok::Ident, "message name");
        return e;
      }
      e = parseSend(loc, std::move(e));
    } else {
      break;
    }
  }
  while (at(Tok::Inc) || at(Tok::Dec)) {
    bool inc = at(Tok::Inc);
    SourceLoc loc = cur().loc;
    advance();
    if (!isLvalue(*e)) diag_.error(e->loc, "invalid operand for ++/--");
    e = std::make_unique<IncDecExpr>(loc, inc, false, std::move(e));
  }
  return e;
}

// {| params | expr, ... } or { elem, ... } (the opening brace is current).
ExprPtr Parser::parseBraced() {
  SourceLoc loc = cur().loc;
  advance();
  if (accept(Tok::Pipe)) {
    auto blk = std::make_unique<BlockExpr>(loc);
    if (!at(Tok::Pipe)) {
      do {
        if (!at(Tok::Ident)) {
          expect(Tok::Ident, "codeblock parameter");
          break;
        }
        blk->params.push_back({cur().loc, cur().upper, {}});
        advance();
        blk->params.back().declared = parseDeclaredType(false); // `|` ends the parameters
      } while (accept(Tok::Comma));
    }
    expect(Tok::Pipe, "'|'");
    if (at(Tok::EndOfStmt)) { // an extended codeblock: statements up to a line that starts with }
      blk->extended = true;
      ++braceBlocks_;
      blk->statements = parseBlock({});
      --braceBlocks_;
      expect(Tok::RBrace, "'}'");
      return blk;
    }
    do { // the body has at least one expression, as in Clipper
      blk->body.push_back(parseExpr());
    } while (accept(Tok::Comma));
    expect(Tok::RBrace, "'}'");
    return blk;
  }
  if (accept(Tok::FatArrow)) { // {=>}: an empty hash
    expect(Tok::RBrace, "'}'");
    return std::make_unique<HashLitExpr>(loc);
  }
  auto arr = std::make_unique<ArrayLitExpr>(loc);
  if (at(Tok::Comma) || at(Tok::RBrace) || at(Tok::At) || at(Tok::Ellipsis)) {
    arr->elems = parseArgs(Tok::RBrace, false, true);
    expect(Tok::RBrace, "'}'");
    return arr;
  }
  ExprPtr first = parseExpr();
  if (accept(Tok::FatArrow)) { // { k => v, ... }
    auto hash = std::make_unique<HashLitExpr>(loc);
    hash->keys.push_back(std::move(first));
    hash->values.push_back(parseExpr());
    while (accept(Tok::Comma)) {
      hash->keys.push_back(parseExpr());
      expect(Tok::FatArrow, "'=>'");
      hash->values.push_back(parseExpr());
    }
    expect(Tok::RBrace, "'}'");
    return hash;
  }
  arr->elems.push_back(std::move(first));
  if (accept(Tok::Comma)) { // the rest as arguments: { a, } has a NIL last
    std::vector<ExprPtr> rest = parseArgs(Tok::RBrace, false, true);
    if (rest.empty()) rest.push_back(std::make_unique<NilExpr>(cur().loc));
    for (ExprPtr &e : rest) arr->elems.push_back(std::move(e));
  }
  expect(Tok::RBrace, "'}'");
  return arr;
}

// Empty arguments - f( a, , b ) - are passed as NIL. `refs`: the arguments of
// a function call or a message, where `@` passes a variable or element by reference.
// `spread`: `...` may stand for the arguments of the function past its
// parameters (a call, a send, an array literal), as the last of the list.
std::vector<ExprPtr> Parser::parseArgs(Tok close, bool refs, bool spread) {
  std::vector<ExprPtr> args;
  if (at(close)) return args;
  while (true) {
    if (at(Tok::Comma) || at(close)) {
      args.push_back(std::make_unique<NilExpr>(cur().loc));
    } else if (atFunctionRef()) { // a value, which an operator or a message may follow
      args.push_back(parseExpr());
    } else if (at(Tok::At)) {
      if (!refs) diag_.error(cur().loc, "'@' (by reference) is supported only in the arguments of a call or a message");
      args.push_back(parseRef());
    } else if (at(Tok::Ellipsis)) {
      if (!spread) diag_.error(cur().loc, "'...' is supported only in the arguments of a call or in an array");
      args.push_back(std::make_unique<SpreadExpr>(cur().loc));
      advance();
      if (spread && at(Tok::Comma)) diag_.error(cur().loc, "'...' must be the last argument or element of its list");
    } else {
      args.push_back(parseExpr());
    }
    if (!accept(Tok::Comma)) break;
  }
  return args;
}

// @name or @name[i]... (the '@' is current).
ExprPtr Parser::parseRef() {
  SourceLoc loc = cur().loc;
  bool function = atFunctionRef(); // @name(): the call alone; what follows (:Name, [1]) applies to the reference
  advance();
  if (function && (cur().upper == "IIF" || cur().upper == "IF")) { // an operator written as a call
    diag_.error(loc, cur().upper + "() is not a function: it has no reference");
    advance();
    advance();
    parseArgs(Tok::RParen, false, false);
    expect(Tok::RParen, "')'");
    return std::make_unique<NilExpr>(loc);
  }
  ExprPtr target = function ? parsePrimary() : parsePostfix();
  if (target->kind == ExprKind::Call) { // @name(): a function reference
    auto &c = static_cast<CallExpr &>(*target);
    if (!c.args.empty()) diag_.error(c.loc, "a function reference (@" + c.name + "()) takes no arguments");
    c.reference = true;
  } else if (target->kind == ExprKind::Field)
    diag_.error(target->loc, "a field cannot be passed by reference");
  else if (!isLvalue(*target) || target->kind == ExprKind::Send || target->parenthesized)
    diag_.error(target->loc, "only a variable or an array element can be passed by reference");
  return std::make_unique<RefExpr>(loc, std::move(target));
}

// `&name` (with an identifier right after it, no blanks between) starts a
// macro name; so does an identifier right before one (`prefix&name.`).
bool Parser::atMacroName() const {
  if (at(Tok::Amp)) return ahead().kind == Tok::Ident && !ahead().spaceBefore;
  return at(Tok::Ident) && ahead().kind == Tok::Amp && !ahead().spaceBefore && ahead(2).kind == Tok::Ident &&
         !ahead(2).spaceBefore;
}

// `&(` where an operand starts: the macro of an expression.
bool Parser::atMacroParen() const { return at(Tok::Amp) && ahead().kind == Tok::LParen; }

// A macro name's text: the variable for `&name` (or `&name.`) alone; when
// identifiers are joined to it with no blanks between (`&name.suffix`,
// `prefix&name.`), the name as written, which Clipper's text substitution
// turns into the name when the code runs ("ABC&NAME.Z").
ExprPtr Parser::parseMacroText() {
  SourceLoc loc = cur().loc;
  std::string written;
  std::unique_ptr<VarExpr> alone;
  size_t parts = 0;
  for (bool first = true; first || !cur().spaceBefore; first = false, ++parts) {
    if (at(Tok::Amp) && ahead().kind == Tok::Ident && !ahead().spaceBefore) {
      advance();
      alone = std::make_unique<VarExpr>(cur().loc, cur().upper);
      written += "&" + cur().upper;
      advance();
      if (at(Tok::Dot) && !cur().spaceBefore) { // the dot ends the name
        written += ".";
        advance();
      }
    } else if (at(Tok::Ident)) {
      written += cur().upper;
      advance();
    } else {
      break;
    }
  }
  if (parts == 1) return alone;
  return std::make_unique<MacroTextExpr>(loc, std::move(written));
}

// What gives a macro's text: a macro name, or the expression of `&( expr )`.
ExprPtr Parser::parseMacroOperand() {
  if (!atMacroParen()) return parseMacroText();
  advance();
  advance();
  ExprPtr text = parseExpr();
  expect(Tok::RParen, "')'");
  return text;
}

// A macro: a macro name or `&( expr )`, and a call when `(` follows. Before `->`, the text names a work area
// (`&cAlias->name`, `&cAlias->( expr )`): it is not compiled.
ExprPtr Parser::parseMacro() {
  SourceLoc loc = cur().loc;
  ExprPtr text = parseMacroOperand();
  if (accept(Tok::Arrow)) return parseAliased(loc, "", std::move(text), true);
  if (!accept(Tok::LParen)) return std::make_unique<MacroExpr>(loc, std::move(text));
  auto call = std::make_unique<MacroCallExpr>(loc, std::move(text));
  call->args = parseArgs(Tok::RParen, true, false);
  expect(Tok::RParen, "')'");
  return call;
}

// The message (current: a name, or a macro that gives it) sent to `object`, with its arguments. Super:message
// and ::Super:message (or Self:Super:message) may be the ancestors' member,
// which Sema decides (SendExpr::super).
ExprPtr Parser::parseSend(SourceLoc loc, ExprPtr object) {
  bool super = false;
  if (object->kind == ExprKind::Var) {
    auto &v = static_cast<VarExpr &>(*object);
    super = v.name == "SUPER" && !v.memvarAlias;
  } else if (object->kind == ExprKind::Send) {
    auto &inner = static_cast<SendExpr &>(*object);
    super = inner.message == "SUPER" && !inner.withArgs && inner.object->kind == ExprKind::Var &&
            static_cast<VarExpr &>(*inner.object).name == "SELF" && !static_cast<VarExpr &>(*inner.object).memvarAlias;
  }
  ExprPtr text = atMacroName() || atMacroParen() ? parseMacroOperand() : nullptr;
  auto send = std::make_unique<SendExpr>(loc, std::move(object), text ? std::string() : cur().upper);
  send->super = super;
  if (text) send->messageText = std::move(text);
  else advance();
  if (accept(Tok::LParen)) {
    send->withArgs = true;
    send->args = parseArgs(Tok::RParen, true, true);
    expect(Tok::RParen, "')'");
  }
  return send;
}

// `@name(` where an operand starts: a function reference.
bool Parser::atFunctionRef() const {
  return at(Tok::At) && ahead().kind == Tok::Ident && ahead(2).kind == Tok::LParen;
}

ExprPtr Parser::parsePrimary() {
  const Token &t = cur();
  SourceLoc loc = t.loc;
  if (atMacroName() || atMacroParen()) return parseMacro();
  if (atFunctionRef()) return parseRef();
  if (at(Tok::Colon) && (ahead().kind == Tok::Ident || ahead().kind == Tok::Amp)) { // :message in WITH OBJECT
    advance();
    if (!at(Tok::Ident) && !atMacroName() && !atMacroParen()) {
      expect(Tok::Ident, "message name");
      return std::make_unique<NilExpr>(loc);
    }
    if (withObjects_.empty()) { // reported, and parsed as a message to NIL
      diag_.error(loc, "':' without an object is valid only in WITH OBJECT");
      return parseSend(loc, std::make_unique<NilExpr>(loc));
    }
    return parseSend(loc, std::make_unique<VarExpr>(loc, withObjects_.back()));
  }
  if (at(Tok::DoubleColon)) { // ::message is Self:message
    advance();
    if (!at(Tok::Ident) && !atMacroName() && !atMacroParen()) {
      expect(Tok::Ident, "message name");
      return std::make_unique<NilExpr>(loc);
    }
    auto self = std::make_unique<VarExpr>(loc, "SELF");
    self->methodSelf = true;
    return parseSend(loc, std::move(self));
  }
  switch (t.kind) {
  case Tok::Number: {
    auto e = std::make_unique<NumberExpr>(loc, t.isInt, t.ival, t.dval, t.dec, t.width);
    e->isUnsigned = t.isUnsigned;
    advance();
    return e;
  }
  case Tok::String: {
    ExprPtr e;
    if (!MacroTextExpr::names(t.text).empty()) e = std::make_unique<MacroTextExpr>(loc, t.text);
    else e = std::make_unique<StringExpr>(loc, t.text);
    advance();
    return e;
  }
  case Tok::True: advance(); return std::make_unique<LogicalExpr>(loc, true);
  case Tok::False: advance(); return std::make_unique<LogicalExpr>(loc, false);
  case Tok::LBrace:
    return parseBraced();
  case Tok::LParen: { // ( expr ) or the expression list ( expr, expr, ... )
    advance();
    ExprPtr e = parseExpr();
    if (at(Tok::Comma)) {
      auto list = std::make_unique<ListExpr>(loc);
      list->exprs.push_back(std::move(e));
      while (accept(Tok::Comma)) list->exprs.push_back(parseExpr());
      e = std::move(list);
    }
    expect(Tok::RParen, "')'");
    e->parenthesized = true;
    if (accept(Tok::Arrow)) return parseAliased(loc, "", std::move(e)); // (expr)->...: the work area it names
    return e;
  }
  case Tok::Ident: {
    std::string name = t.upper;
    if (ahead().kind == Tok::LParen) {
      advance();
      advance();
      if (name == "IIF" || name == "IF") {
        auto args = parseArgs(Tok::RParen, false, false);
        expect(Tok::RParen, "')'");
        if (args.size() != 3) {
          diag_.error(loc, name + "() requires exactly 3 arguments");
          return std::make_unique<NilExpr>(loc);
        }
        return std::make_unique<IIfExpr>(loc, std::move(args[0]), std::move(args[1]), std::move(args[2]));
      }
      auto call = std::make_unique<CallExpr>(loc, name);
      call->args = parseArgs(Tok::RParen, true, true);
      expect(Tok::RParen, "')'");
      return call;
    }
    advance();
    if (name == "NIL") return std::make_unique<NilExpr>(loc);
    if (at(Tok::Arrow)) { // M->name and MEMVAR->name: a memory variable; other aliases name work areas
      advance();
      if ((name == "M" || name == "MEMVAR") && at(Tok::Ident)) {
        auto v = std::make_unique<VarExpr>(cur().loc, cur().upper);
        advance();
        v->memvarAlias = true;
        return v;
      }
      if ((name == "M" || name == "MEMVAR") && (atMacroName() || atMacroParen()))
        return parseAliasedMacro(loc, std::make_unique<StringExpr>(loc, "M->"));
      return parseAliased(loc, name == "FIELD" || name == "_FIELD" ? "" : name, nullptr);
    }
    return std::make_unique<VarExpr>(loc, name);
  }
  default:
    diag_.error(loc, std::string("expected expression, found ") + tokName(t.kind));
    // A closing bracket is left for the construct it closes (no second error).
    if (!atEndOfStmt() && t.kind != Tok::RParen && t.kind != Tok::RBracket && t.kind != Tok::RBrace) advance();
    return std::make_unique<NilExpr>(loc);
  }
}

// A name given by a macro after an alias (`alias->&name`, `FIELD->&( expr )`, `M->&name`): the macro of the text the
// alias makes with the name, which reads and assigns what that text names.
ExprPtr Parser::parseAliasedMacro(SourceLoc loc, ExprPtr prefix) {
  ExprPtr text;
  if (atMacroParen()) {
    advance();
    advance();
    text = parseExpr();
    expect(Tok::RParen, "')'");
  } else {
    text = parseMacroText();
  }
  return std::make_unique<MacroExpr>(
      loc, std::make_unique<BinaryExpr>(loc, BinOp::Add, std::move(prefix), std::move(text)));
}

// What follows `alias->` (after an alias, FIELD or _FIELD, or a parenthesized expression naming the work area): a
// field name, or a parenthesized expression (list) evaluated with that work area current, which becomes
// __AreaEval( alias, {|| ... } ). After FIELD->alias-> only a field name. After FIELD-> (or _FIELD->, which REPLACE
// puts before its target), an inner alias decides, as in Clipper: FIELD->FIELD->name is the field, _FIELD->M->name
// the memory variable.
ExprPtr Parser::parseAliased(SourceLoc loc, std::string alias, ExprPtr aliasExpr, bool aliasIsText) {
  bool fieldAlias = alias.empty() && !aliasExpr && at(Tok::Ident) && ahead().kind == Tok::Arrow;
  if (fieldAlias) {
    const std::string &inner = cur().upper;
    if (inner == "FIELD" || inner == "_FIELD" || inner == "M" || inner == "MEMVAR") return parsePrimary();
  }
  if (fieldAlias) { // FIELD->alias->name
    alias = cur().upper;
    advance();
    advance();
  }
  if (at(Tok::LParen) && !fieldAlias && (aliasExpr || !alias.empty())) {
    advance();
    auto block = std::make_unique<BlockExpr>(loc);
    block->body.push_back(parseExpr());
    while (accept(Tok::Comma)) block->body.push_back(parseExpr());
    expect(Tok::RParen, "')'");
    auto call = std::make_unique<CallExpr>(loc, "__AREAEVAL");
    call->args.push_back(aliasExpr ? std::move(aliasExpr) : std::make_unique<StringExpr>(loc, alias));
    call->args.push_back(std::move(block));
    return call;
  }
  if (atMacroName() || atMacroParen()) { // FIELD->&name, alias->&name, FIELD->alias->&( expr ), &cAlias->&name
    if (aliasExpr && aliasIsText) {
      auto arrow = std::make_unique<StringExpr>(loc, "->");
      auto prefix = std::make_unique<BinaryExpr>(loc, BinOp::Add, std::move(aliasExpr), std::move(arrow));
      return parseAliasedMacro(loc, std::move(prefix));
    }
    if (!aliasExpr) {
      std::string prefix = alias.empty() ? "FIELD->" : (fieldAlias ? "FIELD->" : "") + alias + "->";
      return parseAliasedMacro(loc, std::make_unique<StringExpr>(loc, prefix));
    }
  }
  if (!at(Tok::Ident)) {
    expect(Tok::Ident, "a field name");
    if (at(Tok::LParen)) parsePrimary(); // FIELD->alias->( ... ): passed over, reported once
    return std::make_unique<NilExpr>(loc);
  }
  std::string name = cur().upper;
  advance();
  return std::make_unique<FieldExpr>(loc, std::move(alias), std::move(aliasExpr), std::move(name));
}

} // namespace xb
