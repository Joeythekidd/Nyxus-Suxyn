// Unit test for the equalizer layout/presets (no Qt). Build: see CMake target nyxus-media-eqtest.
#include "../src/eqpresets.h"
#include <cstdio>
static int fails = 0;
#define CHECK(c) do { if (!(c)) { std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); ++fails; } } while (0)
int main()
{
    const auto &b = eqp::builtins();
    // layout: approved Deep Bass frequencies
    const double want[] = { 31, 50, 80, 125, 250, 500, 2000, 4000, 8000, 16000 };
    for (int i = 0; i < eqp::kBands; ++i) CHECK(eqp::kFreqs[i] == want[i]);
    // Deep Bass first, locked, exact gains
    CHECK(std::string(b[0].name) == "Deep Bass" && b[0].locked);
    const double deep[] = { 8.5, 6, 5, 2, -2, -0.5, 1, 2, 3, 3 };
    CHECK(eqp::sameBands(b[0].g, deep, 1e-9));
    // only Deep Bass is locked; 8 new + 14 legacy presets, all within +/-12 dB
    int locked = 0;
    for (const auto &p : b) { locked += p.locked; for (double g : p.g) CHECK(g >= -12 && g <= 12); }
    CHECK(locked == 1);
    CHECK(b.size() == 22);
    // legacy remap: old 62 Hz -> 50, 125 -> 80 midpoint of 62/125 -> then 125 stays, 1k dropped
    const double old[] = { 6.5, 5.5, 4.0, 2.0, 0, 0, 0, 0, 0, 0 };   // Bass Boost
    const auto m = eqp::legacy(old);
    CHECK(m[0] == 6.5 && m[1] == 5.5 && m[2] == 4.75 && m[3] == 4.0 && m[4] == 2.0);
    // names: built-ins and "Custom" are reserved, empty/whitespace is refused, long names are cut
    CHECK(eqp::isBuiltin("Deep Bass") && eqp::isBuiltin("Custom") && !eqp::isBuiltin("My Mix"));
    CHECK(eqp::cleanName("   ").empty());
    CHECK(eqp::cleanName("  My Mix \n") == "My Mix");
    CHECK(eqp::cleanName(std::string(60, 'x')).size() == 32);
    // matching is tolerant to 0.05 dB but not to 0.2 dB
    double t[eqp::kBands]; for (int i = 0; i < eqp::kBands; ++i) t[i] = deep[i];
    t[0] += 0.04; CHECK(eqp::sameBands(t, deep));
    t[0] += 0.2;  CHECK(!eqp::sameBands(t, deep));
    std::printf(fails ? "EQTEST FAIL (%d)\n" : "EQTEST PASS\n", fails);
    return fails ? 1 : 0;
}
