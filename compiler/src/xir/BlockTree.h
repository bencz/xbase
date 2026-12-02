#pragma once

#include "parser/AST.h"

#include <functional>
#include <string>

namespace xb::xir {

// The expression tree of a codeblock literal (docs/data.md#expression-trees): the bytes of xbrt.h's XB_TREE_* format
// that its module registers for the block's function, read by the runtime when a provider asks (b:Expression()).
// Empty for an extended codeblock or one of more than one expression. `boundCall`: whether a call is one only the block
// makes as written (XB_TREE_CALL_BOUND).
std::string blockTree(const BlockExpr &blk, const std::function<bool(const CallExpr &)> &boundCall);

} // namespace xb::xir
