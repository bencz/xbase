#include "xir/BlockTree.h"

#include "common/ByteWriter.h"
#include "xbrt.h" // XB_TREE_*, XB_OPERATOR_*

namespace xb::xir {

namespace {

const char *unaryMessage(UnOp op) {
  switch (op) {
  case UnOp::Neg: return XB_OPERATOR_NEG;
  case UnOp::Not: return XB_OPERATOR_NOT;
  case UnOp::BitNot: return XB_OPERATOR_BITNOT;
  case UnOp::Plus: break; // the value as it is: no node of its own
  }
  return nullptr;
}

const char *binaryMessage(BinOp op) {
  switch (op) {
  case BinOp::Add: return XB_OPERATOR_ADD;
  case BinOp::Sub: return XB_OPERATOR_SUB;
  case BinOp::Mul: return XB_OPERATOR_MUL;
  case BinOp::Div: return XB_OPERATOR_DIV;
  case BinOp::Mod: return XB_OPERATOR_MOD;
  case BinOp::Pow: return XB_OPERATOR_POW;
  case BinOp::Eq: return XB_OPERATOR_EQ;
  case BinOp::ExactEq: return XB_OPERATOR_EXACT_EQ;
  case BinOp::NotEq: return XB_OPERATOR_NE;
  case BinOp::Lt: return XB_OPERATOR_LT;
  case BinOp::Le: return XB_OPERATOR_LE;
  case BinOp::Gt: return XB_OPERATOR_GT;
  case BinOp::Ge: return XB_OPERATOR_GE;
  case BinOp::In: return XB_OPERATOR_IN;
  case BinOp::BitAnd: return XB_OPERATOR_BITAND;
  case BinOp::BitOr: return XB_OPERATOR_BITOR;
  case BinOp::BitXor: return XB_OPERATOR_BITXOR;
  case BinOp::Shl: return XB_OPERATOR_SHL;
  case BinOp::Shr: return XB_OPERATOR_SHR;
  }
  return nullptr;
}

class TreeWriter {
public:
  TreeWriter(const BlockExpr &blk, const std::function<bool(const CallExpr &)> &boundCall)
      : blk_(blk), boundCall_(boundCall) {}

  std::string write() {
    u(blk_.params.size());
    for (const Param &p : blk_.params) str(p.name);
    node(*blk_.body[0]);
    return std::move(w_.out);
  }

private:
  void kind(unsigned k) { w_.out += (char)k; }
  void u(uint64_t v) { w_.u(v); }
  void str(const std::string &v) { w_.str(v); }
  void nodes(const std::vector<ExprPtr> &list) {
    for (const ExprPtr &e : list) node(*e);
  }

  void number(const NumberExpr &n) {
    if (n.isUnsigned) {
      kind(XB_TREE_UINT);
      u((uint64_t)n.ival);
    } else if (n.isInt) {
      kind(XB_TREE_INT);
      w_.s(n.ival);
      u(n.width);
    } else {
      kind(XB_TREE_DOUBLE);
      w_.d(n.dval);
      u(n.width);
      u(n.dec);
    }
  }

  void variable(const VarExpr &v) {
    switch (v.where) {
    case VarWhere::Frame:
      if (v.slot < blk_.params.size()) {
        kind(XB_TREE_PARAM);
        u(v.slot);
        return;
      }
      break;
    case VarWhere::Capture:
      kind(XB_TREE_CAPTURE);
      u(v.slot);
      str(v.name);
      return;
    case VarWhere::Static:
      kind(XB_TREE_STATIC);
      u(v.slot);
      str(v.name);
      return;
    case VarWhere::Memvar:
      kind(v.fieldFirst ? XB_TREE_NAME : XB_TREE_MEMVAR);
      str(v.name);
      return;
    case VarWhere::Area: // the area's object, found by its name as an undeclared name finds it
      kind(XB_TREE_NAME);
      str(v.name);
      return;
    case VarWhere::Field:
      kind(XB_TREE_FIELD);
      str(v.alias);
      str(v.name);
      return;
    }
    kind(XB_TREE_OTHER);
  }

  void send(const SendExpr &e) {
    if (e.super || e.messageText) {
      kind(XB_TREE_OTHER);
      return;
    }
    if (!e.withArgs) {
      kind(XB_TREE_MEMBER);
      str(e.message);
      node(*e.object);
      return;
    }
    kind(XB_TREE_SEND);
    str(e.message);
    u(e.args.size());
    node(*e.object);
    nodes(e.args);
  }

  void node(const Expr &e) {
    switch (e.kind) {
    case ExprKind::Nil: kind(XB_TREE_NIL); return;
    case ExprKind::Logical: kind(static_cast<const LogicalExpr &>(e).value ? XB_TREE_TRUE : XB_TREE_FALSE); return;
    case ExprKind::Number: number(static_cast<const NumberExpr &>(e)); return;
    case ExprKind::String:
      kind(XB_TREE_STRING);
      str(static_cast<const StringExpr &>(e).value);
      return;
    case ExprKind::Var:
      variable(static_cast<const VarExpr &>(e));
      return;
    case ExprKind::Call: {
      auto &c = static_cast<const CallExpr &>(e);
      if (c.reference) break;
      kind(XB_TREE_CALL);
      str(c.name);
      u(boundCall_(c) ? XB_TREE_CALL_BOUND : 0);
      u(c.args.size());
      nodes(c.args);
      return;
    }
    case ExprKind::Unary: {
      auto &un = static_cast<const UnaryExpr &>(e);
      const char *op = unaryMessage(un.op);
      if (!op) { // unary plus
        node(*un.operand);
        return;
      }
      kind(XB_TREE_UNARY);
      str(op);
      node(*un.operand);
      return;
    }
    case ExprKind::Binary: {
      auto &bin = static_cast<const BinaryExpr &>(e);
      kind(XB_TREE_BINARY);
      str(binaryMessage(bin.op));
      node(*bin.lhs);
      node(*bin.rhs);
      return;
    }
    case ExprKind::And:
    case ExprKind::Or: {
      auto &l = static_cast<const LogicExpr &>(e);
      kind(XB_TREE_BINARY);
      str(e.kind == ExprKind::And ? XB_OPERATOR_AND : XB_OPERATOR_OR);
      node(*l.lhs);
      node(*l.rhs);
      return;
    }
    case ExprKind::IIf: {
      auto &i = static_cast<const IIfExpr &>(e);
      kind(XB_TREE_IIF);
      node(*i.cond);
      node(*i.then);
      node(*i.otherwise);
      return;
    }
    case ExprKind::ArrayLit: {
      auto &a = static_cast<const ArrayLitExpr &>(e);
      kind(XB_TREE_ARRAY);
      u(a.elems.size());
      nodes(a.elems);
      return;
    }
    case ExprKind::HashLit: {
      auto &h = static_cast<const HashLitExpr &>(e);
      kind(XB_TREE_HASH);
      u(h.keys.size());
      for (size_t k = 0; k < h.keys.size(); ++k) {
        node(*h.keys[k]);
        node(*h.values[k]);
      }
      return;
    }
    case ExprKind::Index: {
      auto &i = static_cast<const IndexExpr &>(e);
      kind(XB_TREE_INDEX);
      node(*i.base);
      node(*i.index);
      return;
    }
    case ExprKind::Send: send(static_cast<const SendExpr &>(e)); return;
    case ExprKind::Field: {
      auto &f = static_cast<const FieldExpr &>(e);
      if (f.aliasExpr) break;
      kind(XB_TREE_FIELD);
      str(f.alias);
      str(f.name);
      return;
    }
    default: break;
    }
    kind(XB_TREE_OTHER);
  }

  const BlockExpr &blk_;
  const std::function<bool(const CallExpr &)> &boundCall_;
  ByteWriter w_;
};

} // namespace

std::string blockTree(const BlockExpr &blk, const std::function<bool(const CallExpr &)> &boundCall) {
  if (blk.extended || blk.body.size() != 1) return {};
  return TreeWriter(blk, boundCall).write();
}

} // namespace xb::xir
