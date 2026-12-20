#pragma once
// Equalizer layout and presets, kept free of Qt so tests can compile it alone.
//
// The ten bands are the approved "Deep Bass" layout (the same one the shell's
// media-io.py writes): 31/50/80/125 Hz carry the low end, the old 62 Hz and
// 1 kHz bands are folded into their neighbours. Deep Bass itself is LOCKED: it
// is a constant here, nothing in this app ever rewrites it or the Easy Effects
// preset file it came from. Editing a band turns the state into "Custom"; the
// UI then offers "Save as new", which stores a USER preset (media.json).
#include <array>
#include <cmath>
#include <cstring>
#include <string>
#include <vector>

namespace eqp {

constexpr int kBands = 10;
constexpr double kFreqs[kBands] = { 31, 50, 80, 125, 250, 500, 2000, 4000, 8000, 16000 };

struct Preset { const char *name; double g[kBands]; bool locked; };

// Old layout 31/62/125/250/500/1k/2k/4k/8k/16k -> the new one (as media-io.py).
inline std::array<double, kBands> legacy(const double o[kBands])
{
    return { o[0], o[1], (o[1] + o[2]) / 2.0, o[2], o[3], o[4], o[6], o[7], o[8], o[9] };
}

// Approved presets first (Deep Bass is the default and locked), then the older
// curves remapped onto the new frequencies.
inline const std::vector<Preset> &builtins()
{
    static const std::vector<Preset> v = [] {
        std::vector<Preset> r = {
            { "Deep Bass",        {  8.5,  6,   5,   2,  -2,  -0.5,  1,    2,   3,   3   }, true  },
            { "Bass Max",         {  3,    6,   5,   2,  -2,  -0.5,  1,    2,   3,   3   }, false },
            { "Club / Trap",      {  3,    6,   5,   1,  -2,  -1,    1,    3,   4,   4   }, false },
            { "Balanced",         {  2,    2.5, 1.5, 0,  -1,   0,    0.5,  1.5, 2.5, 2   }, false },
            { "Vocal Clarity",    { -2,   -2,  -1.5,-0.5,-1,   1,    3,    3,   1.5, 0.5 }, false },
            { "Podcast / Speech", { -6,   -5,  -3,  -1,   0,   1,    3,    2,   0,  -2   }, false },
            { "Late Night",       {  1,    1.5, 1,   0,  -1,   0,    1,    1,   0,  -1   }, false },
            { "Flat",             {  0,    0,   0,   0,   0,   0,    0,    0,   0,   0   }, false },
        };
        struct Old { const char *n; double g[kBands]; };
        static const Old olds[] = {
            { "Bass Boost",   {  6.5,  5.5,  4.0,  2.0,  0,    0,    0,    0,    0,    0   } },
            { "Bass Cut",     { -6.0, -5.0, -3.5, -1.5,  0,    0,    0,    0,    0,    0   } },
            { "Treble Boost", {  0,    0,    0,    0,    0.5,  1.5,  3.0,  5.0,  6.5,  7.0 } },
            { "Vocal",        { -2.0, -1.5,  0,    2.5,  4.0,  4.0,  2.5,  1.0,  0,   -1.0 } },
            { "Acoustic",     {  3.5,  2.5,  1.5,  0.5,  1.5,  1.0,  2.0,  3.0,  2.5,  1.5 } },
            { "Rock",         {  4.5,  3.0,  1.0, -1.0, -1.5,  0.5,  2.5,  4.0,  4.5,  4.0 } },
            { "Pop",          { -1.0,  1.5,  3.0,  3.5,  2.5,  0,   -1.0, -1.0,  0,    1.0 } },
            { "Jazz",         {  3.0,  2.0,  0.5,  1.5, -1.0, -1.0,  0,    1.0,  2.5,  3.5 } },
            { "Classical",    {  3.5,  2.5,  1.0,  0,    0,    0,   -1.0, -1.5, -1.5, -2.5 } },
            { "Electronic",   {  4.5,  3.5,  0.5, -1.5, -2.0,  1.0,  0.5,  1.5,  4.0,  4.5 } },
            { "Dance",        {  5.5,  4.0,  1.5,  0,   -1.5, -1.0,  1.0,  2.5,  4.0,  4.5 } },
            { "Hip-Hop",      {  7.0,  5.5,  1.5,  0,   -1.0,  0.5,  1.5,  2.0,  3.0,  3.5 } },
            { "Loudness",     {  5.0,  3.5,  0,   -2.0, -3.0, -2.0,  0,    2.0,  4.0,  5.0 } },
            { "Night",        { -3.0, -2.0,  0,    2.0,  3.0,  3.0,  1.5,  0,   -1.5, -3.0 } },
        };
        for (const Old &o : olds) {
            const auto m = legacy(o.g);
            Preset p{ o.n, {}, false };
            for (int i = 0; i < kBands; ++i) p.g[i] = m[i];
            r.push_back(p);
        }
        return r;
    }();
    return v;
}

inline bool isBuiltin(const std::string &name)
{
    for (const auto &p : builtins()) if (name == p.name) return true;
    return name == "Custom";   // reserved: the label of an unsaved state
}

// A user preset name must be a real, unused, non-reserved label.
inline std::string cleanName(std::string n)
{
    const char *ws = " \t\r\n";
    const size_t a = n.find_first_not_of(ws);
    if (a == std::string::npos) return {};
    n = n.substr(a, n.find_last_not_of(ws) - a + 1);
    if (n.size() > 32) n.resize(32);
    return n;
}

inline bool sameBands(const double *a, const double *b, double tol = 0.05)
{
    for (int i = 0; i < kBands; ++i) if (std::fabs(a[i] - b[i]) > tol) return false;
    return true;
}

} // namespace eqp
