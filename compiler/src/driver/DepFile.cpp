#include "driver/DepFile.h"

#include <fstream>

namespace xb {
namespace {

// A name as Make reads it: a blank or '#' after a backslash, '$' doubled.
std::string makeEscape(const std::string &path) {
  std::string out;
  for (char c : path) {
    if (c == ' ' || c == '#') out += '\\';
    if (c == '$') out += '$';
    out += c;
  }
  return out;
}

} // namespace

bool writeDepFile(const std::string &path, const std::string &target, const std::vector<std::string> &inputs) {
  std::ofstream f(path, std::ios::binary);
  if (!f) return false;
  f << makeEscape(target) << ':';
  for (const std::string &in : inputs) f << " \\\n  " << makeEscape(in);
  f << '\n';
  return (bool)f;
}

// makeEscape's inverse: "\ ", "\#" and "$$" stand for ' ', '#' and '$'; a backslash before a line's end continues the
// rule, which another line's end ends (the phony rules of -MP follow). Any other backslash is a name's (a Windows
// path's).
std::vector<std::string> readDependencies(llvm::StringRef text) {
  std::vector<std::string> files;
  size_t colon = text.find(": ");
  if (colon == llvm::StringRef::npos) return files;
  std::string word;
  auto flush = [&] {
    if (!word.empty()) files.push_back(word);
    word.clear();
  };
  for (size_t k = colon + 2; k < text.size(); ++k) {
    char c = text[k];
    char next = k + 1 < text.size() ? text[k + 1] : '\0';
    if (c == '\\' && (next == ' ' || next == '#')) {
      word += next;
      ++k;
    } else if (c == '\\' && (next == '\n' || next == '\r')) {
      flush();
      k += next == '\r' && k + 2 < text.size() && text[k + 2] == '\n' ? 2 : 1;
    } else if (c == '$' && next == '$') {
      word += '$';
      ++k;
    } else if (c == '\n' || c == '\r') {
      break;
    } else if (c == ' ' || c == '\t') {
      flush();
    } else {
      word += c;
    }
  }
  flush();
  return files;
}

} // namespace xb
