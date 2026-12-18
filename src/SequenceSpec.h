// Input Sequence - the sequence grammar and number formatting.
// Pure C++ (no Windows, no AppKit): a direct port of the parser in
// dasu88/NPPInputSequence src/InputSequencePlugin.cpp (v1.5.3), kept
// behaviour-identical; tests/spec_parity.cpp checks it against the original.
#pragma once

#include <string>

namespace isq {

struct SequenceSpec {
    long long start;
    long long step;
    int digits;
    int radix;
    bool alphabetic;
    std::string prefix;   // UTF-8
    std::string suffix;   // UTF-8
    bool literalOnly;
};

// Grammar: [prefix] start (+|-) step [suffix] [:digits [:radix]] [suffix]
// Text in single quotes is literal. Returns false with an English message on error.
bool parseSpec(std::wstring input, SequenceSpec &result, std::wstring &error);

// The value for one selection: prefix + [-] digits (padded) + suffix.
std::string formatNumber(long long value, const SequenceSpec &spec);

std::string toUtf8(const std::wstring &text);

}  // namespace isq
