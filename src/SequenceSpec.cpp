// Input Sequence - the sequence grammar and number formatting.
// Ported from dasu88/NPPInputSequence src/InputSequencePlugin.cpp (v1.5.3).
// The logic is unchanged; only WideCharToMultiByte is replaced by a portable
// UTF-8 encoder (wchar_t is UTF-32 on macOS).
#include "SequenceSpec.h"

#include <algorithm>
#include <climits>
#include <cwctype>
#include <vector>

namespace isq {
namespace {

void trim(std::wstring &text) {
    const auto first = text.find_first_not_of(L" \t\r\n");
    if (first == std::wstring::npos) { text.clear(); return; }
    const auto last = text.find_last_not_of(L" \t\r\n");
    text = text.substr(first, last - first + 1);
}

bool parseInteger(const std::wstring &source, int radix, long long &value) {
    if (source.empty() || radix < 2 || radix > 36) return false;
    size_t index = 0;
    bool negative = false;
    if (source[index] == L'+' || source[index] == L'-') negative = source[index++] == L'-';
    if (index == source.size()) return false;
    unsigned long long total = 0;
    for (; index < source.size(); ++index) {
        wchar_t c = source[index];
        int digit = c >= L'0' && c <= L'9' ? c - L'0' :
                    c >= L'a' && c <= L'z' ? c - L'a' + 10 :
                    c >= L'A' && c <= L'Z' ? c - L'A' + 10 : -1;
        if (digit < 0 || digit >= radix || total > (ULLONG_MAX - digit) / static_cast<unsigned>(radix)) return false;
        total = total * radix + digit;
    }
    if (negative) {
        if (total > static_cast<unsigned long long>(LLONG_MAX) + 1ULL) return false;
        value = total == static_cast<unsigned long long>(LLONG_MAX) + 1ULL ? LLONG_MIN : -static_cast<long long>(total);
    } else {
        if (total > static_cast<unsigned long long>(LLONG_MAX)) return false;
        value = static_cast<long long>(total);
    }
    return true;
}

bool parseAlphabetic(const std::wstring &source, int radix, long long &value) {
    if (source.empty() || radix < 2 || radix > 26) return false;
    unsigned long long total = 0;
    for (wchar_t c : source) {
        int digit = c >= L'A' && c <= L'Z' ? c - L'A' : c >= L'a' && c <= L'z' ? c - L'a' : -1;
        if (digit < 0 || digit >= radix || total > (ULLONG_MAX - digit) / static_cast<unsigned>(radix)) return false;
        total = total * radix + digit;
    }
    if (total > static_cast<unsigned long long>(LLONG_MAX)) return false;
    value = static_cast<long long>(total);
    return true;
}

bool isAlphabetic(const std::wstring &value) {
    return !value.empty() && std::all_of(value.begin(), value.end(), [](wchar_t c) {
        return (c >= L'A' && c <= L'Z') || (c >= L'a' && c <= L'z');
    });
}

std::wstring removeLiteralQuotes(const std::wstring &text) {
    std::wstring result;
    bool quoted = false;
    for (wchar_t c : text) {
        if (c == L'\'') { quoted = !quoted; continue; }
        result += c;
    }
    return result;
}

bool parseDecimalPrefix(const std::wstring &source, long long &value, std::wstring &suffix) {
    size_t end = 0;
    while (end < source.size() && source[end] >= L'0' && source[end] <= L'9') ++end;
    if (end == 0) return false;
    suffix = source.substr(end);
    return parseInteger(source.substr(0, end), 10, value);
}

bool isSyntaxCharacter(wchar_t c) {
    return (c >= L'0' && c <= L'9') || (c >= L'A' && c <= L'Z') || (c >= L'a' && c <= L'z') ||
           c == L'+' || c == L'-' || c == L':' || iswspace(c);
}

void splitSequenceAndLiterals(const std::wstring &input, std::wstring &core, std::wstring &prefix, std::wstring &suffix) {
    bool quoted = false;
    bool coreStarted = false;
    bool suffixStarted = false;
    for (wchar_t c : input) {
        if (c == L'\'') { quoted = !quoted; continue; }
        if (!coreStarted && !quoted && ((c >= L'0' && c <= L'9') || (c >= L'A' && c <= L'Z') || (c >= L'a' && c <= L'z'))) {
            coreStarted = true;
        }
        if (coreStarted && !suffixStarted && !quoted && isSyntaxCharacter(c)) {
            core += c;
        } else if (!coreStarted) {
            prefix += c;
        } else {
            suffixStarted = true;
            suffix += c;
        }
    }
}

}  // namespace

std::string toUtf8(const std::wstring &text) {
    std::string out;
    out.reserve(text.size());
    for (wchar_t wc : text) {
        auto c = static_cast<uint32_t>(wc);
        if (c > 0x10FFFF || (c >= 0xD800 && c <= 0xDFFF)) c = 0xFFFD;
        if (c < 0x80) out += static_cast<char>(c);
        else if (c < 0x800) { out += static_cast<char>(0xC0 | (c >> 6)); out += static_cast<char>(0x80 | (c & 0x3F)); }
        else if (c < 0x10000) {
            out += static_cast<char>(0xE0 | (c >> 12)); out += static_cast<char>(0x80 | ((c >> 6) & 0x3F));
            out += static_cast<char>(0x80 | (c & 0x3F));
        } else {
            out += static_cast<char>(0xF0 | (c >> 18)); out += static_cast<char>(0x80 | ((c >> 12) & 0x3F));
            out += static_cast<char>(0x80 | ((c >> 6) & 0x3F)); out += static_cast<char>(0x80 | (c & 0x3F));
        }
    }
    return out;
}

bool parseSpec(std::wstring input, SequenceSpec &result, std::wstring &error) {
    trim(input);
    std::wstring core, prefix, literalSuffix;
    splitSequenceAndLiterals(input, core, prefix, literalSuffix);
    trim(core);
    if (core.empty()) {
        result = {0, 0, 0, 10, false, toUtf8(prefix + literalSuffix), {}, true};
        return true;
    }
    input = core;
    std::vector<std::wstring> parts;
    size_t offset = 0;
    while (true) {
        const size_t colon = input.find(L':', offset);
        parts.push_back(input.substr(offset, colon == std::wstring::npos ? std::wstring::npos : colon - offset));
        if (colon == std::wstring::npos) break;
        offset = colon + 1;
    }
    if (parts.size() > 3) {
        error = L"Expected: start+step[suffix] [:digits [:radix]]"; return false;
    }
    for (auto &part : parts) trim(part);
    std::wstring expression = parts[0];
    long long digitsValue = 0, radixValue = 0;
    std::wstring suffixFromFields;
    bool radixSpecified = parts.size() == 3 && !parts[2].empty();
    const bool digitsSpecified = parts.size() >= 2 && !parts[1].empty();
    if (digitsSpecified) {
        std::wstring tail;
        if (!parseDecimalPrefix(parts[1], digitsValue, tail) || digitsValue < 0 || digitsValue > 128) {
            error = L"digits must be an integer between 0 and 128."; return false;
        }
        suffixFromFields += tail;
    }
    if (radixSpecified) {
        std::wstring tail;
        if (!parseDecimalPrefix(parts[2], radixValue, tail) || radixValue < 2 || radixValue > 36) {
            error = L"radix must be an integer between 2 and 36."; return false;
        }
        suffixFromFields += tail;
    }
    const size_t candidateOperator = expression.find_first_of(L"+-", 1);
    std::wstring start = candidateOperator == std::wstring::npos ? expression : expression.substr(0, candidateOperator);
    trim(start);
    const bool alphabetic = !radixSpecified && isAlphabetic(start);
    if (!radixSpecified) radixValue = alphabetic ? 26 : 10;
    if (!digitsSpecified && !alphabetic && start.size() > 1 && start[0] == L'0') digitsValue = static_cast<long long>(start.size());
    std::wstring step = L"1", suffix;
    bool subtract = false;
    bool hasOperator = false;
    if (candidateOperator != std::wstring::npos) {
        size_t stepStart = candidateOperator + 1;
        while (stepStart < expression.size() && iswspace(expression[stepStart])) ++stepStart;
        const wchar_t firstStepCharacter = stepStart < expression.size() ? expression[stepStart] : L'\0';
        const int firstStepDigit = firstStepCharacter >= L'0' && firstStepCharacter <= L'9' ? firstStepCharacter - L'0'
            : firstStepCharacter >= L'a' && firstStepCharacter <= L'z' ? firstStepCharacter - L'a' + 10
            : firstStepCharacter >= L'A' && firstStepCharacter <= L'Z' ? firstStepCharacter - L'A' + 10 : -1;
        hasOperator = firstStepDigit >= 0 && firstStepDigit < radixValue;
        if (!hasOperator) {
            suffix = expression.substr(candidateOperator);
        } else {
            subtract = expression[candidateOperator] == L'-';
            size_t stepEnd = stepStart;
            while (stepEnd < expression.size()) {
                const wchar_t c = expression[stepEnd];
                const int digit = c >= L'0' && c <= L'9' ? c - L'0' : c >= L'a' && c <= L'z' ? c - L'a' + 10
                                : c >= L'A' && c <= L'Z' ? c - L'A' + 10 : -1;
                if (digit < 0 || digit >= radixValue) break;
                ++stepEnd;
            }
            if (stepEnd > stepStart) step = expression.substr(stepStart, stepEnd - stepStart);
            suffix = expression.substr(stepEnd);
        }
    }
    trim(start); trim(step);
    long long startValue{}, stepValue{};
    const bool validStart = alphabetic ? parseAlphabetic(start, static_cast<int>(radixValue), startValue)
                                       : parseInteger(start, static_cast<int>(radixValue), startValue);
    if (!validStart || !parseInteger(step, static_cast<int>(radixValue), stepValue) || stepValue < 0) {
        error = L"start and step must be valid for the selected radix; step cannot be negative."; return false;
    }
    result = {startValue, subtract ? -stepValue : stepValue, static_cast<int>(digitsValue), static_cast<int>(radixValue),
              alphabetic, toUtf8(prefix), toUtf8(removeLiteralQuotes(suffix + suffixFromFields) + literalSuffix), false};
    return true;
}

std::string formatNumber(long long value, const SequenceSpec &spec) {
    const char *alphabet = spec.alphabetic ? "ABCDEFGHIJKLMNOPQRSTUVWXYZ" : "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    bool negative = value < 0;
    unsigned long long number = negative ? static_cast<unsigned long long>(-(value + 1)) + 1ULL
                                         : static_cast<unsigned long long>(value);
    std::string output;
    do { output.insert(output.begin(), alphabet[number % spec.radix]); number /= spec.radix; } while (number);
    while (static_cast<int>(output.size()) < spec.digits) output.insert(output.begin(), spec.alphabetic ? 'A' : '0');
    return spec.prefix + (negative ? "-" : "") + output + spec.suffix;
}

}  // namespace isq
