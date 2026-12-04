#pragma once

#include "xir/IR.h"

#include <string>

namespace xb::xir {

// What the code generator is given (--stats): for each function of the module, its instructions and those in generic
// copies (BasicBlock::generic), and its operations on items (`binary`, `unary`) by what the type inference knows of
// their operands: each of one type, some of several types, some of any type. Then the module's totals.
std::string statistics(const Module &m);

} // namespace xb::xir
