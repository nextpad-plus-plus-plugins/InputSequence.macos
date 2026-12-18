// Parity test: the port (src/SequenceSpec.cpp) against the ORIGINAL parser,
// extracted verbatim from the Windows source by tests/run_tests.sh into
// orig_extract.inc and compiled here with a two-function Windows shim.
#include "../src/SequenceSpec.h"

#include <climits>
#include <cstdio>
#include <cwctype>
#include <string>
#include <vector>
#include <algorithm>

namespace orig {
// ── minimal Windows shim for the extracted code ──
constexpr unsigned CP_UTF8 = 65001;
inline int WideCharToMultiByte(unsigned, unsigned, const wchar_t *src, int n, char *dst, int cap, void *, void *) {
    std::string s = isq::toUtf8(std::wstring(src, (size_t)n));
    if (dst) { std::copy(s.begin(), s.begin() + std::min<size_t>(s.size(), (size_t)cap), dst); }
    return (int)s.size();
}
#include "orig_extract.inc"
}  // namespace orig

static int checks = 0, fails = 0;

static std::string describe(bool ok, const std::string &err, bool literal, const std::vector<std::string> &vals) {
    std::string s = ok ? "ok" : "ERR";
    if (!ok) return s + "{" + err + "}";
    s += literal ? " literal" : "";
    for (auto &v : vals) s += " [" + v + "]";
    return s;
}

int main() {
    const std::vector<std::wstring> inputs = {
        L"0+1", L"1", L"1+2", L"10-3", L"001+5", L"5+1:4", L"5+1:4:16", L"ff+1::16", L"A+1", L"a", L"Z+1",
        L"AA+2", L"B-1", L"1+1:3:2", L"7+0", L"0-1", L"-5+1", L"+3+1", L"1+1x", L"1+x", L"'id-'1+1",
        L"'#'1+1' '", L"'row_'01+1'.txt'", L"no digits here?", L"'literal only'", L"", L"   ", L"1:2:3:4",
        L"1+1:200", L"1+1:3:40", L"1+1:3:1", L"1:", L"1::", L"1+1:3abc", L"1+1:2:16h", L"zz:2:36", L"1 + 2",
        L"9223372036854775807+1", L"-9223372036854775808+1", L"99999999999999999999+1", L"1+-1", L"0x10+1",
        L"été 1+1", L"1+1 → done", L"a+1:3", L"A+1:3:10", L"12abc+1", L"0+1:0", L"1-1-1",
    };
    for (const auto &in : inputs) {
        isq::SequenceSpec a{}; std::wstring ea;
        orig::SequenceSpec b{}; std::wstring eb;
        bool oka = isq::parseSpec(in, a, ea);
        bool okb = orig::parseSpec(in, b, eb);
        std::vector<std::string> va, vb;
        if (oka) for (int i = 0; i < 6; i++) va.push_back(a.literalOnly ? a.suffix : isq::formatNumber(a.start + a.step * i, a));
        if (okb) for (int i = 0; i < 6; i++) vb.push_back(b.literalOnly ? b.suffix : orig::formatNumber(b.start + b.step * i, b));
        std::string da = describe(oka, isq::toUtf8(ea), a.literalOnly, va);
        std::string db = describe(okb, isq::toUtf8(eb), b.literalOnly, vb);
        bool same = da == db && (!oka || (a.start == b.start && a.step == b.step && a.digits == b.digits &&
                    a.radix == b.radix && a.alphabetic == b.alphabetic && a.prefix == b.prefix && a.suffix == b.suffix));
        checks++; if (!same) fails++;
        std::printf("%s %-28s %s\n", same ? "[PASS]" : "[FAIL]", ("\"" + isq::toUtf8(in) + "\"").c_str(), da.c_str());
        if (!same) std::printf("       original:                    %s\n", db.c_str());
    }
    std::printf("%d/%d parity checks passed\n", checks - fails, checks);
    return fails ? 1 : 0;
}
