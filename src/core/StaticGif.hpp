#ifndef ZALO10_STATIC_GIF_HPP
#define ZALO10_STATIC_GIF_HPP

#include <cstddef>
#include <vector>
#include <map>

// Single-frame GIF89a encoder (C++03, no Qt).
//
// Static stickers (PNG/WebP) are sent through Zalo's `gif` endpoint so that transparency survives
// (photo upload re-encodes to JPEG). That endpoint stores the file as it is, and Zalo PC accepts a PNG
// inside it, but iOS only decodes a real GIF: the bubble stayed an empty blue box. Wrapping the static
// picture into a genuine one-frame GIF fixes it on every client.
namespace StaticGif {
using std::size_t;

namespace detail {

struct BitWriter {
    std::vector<unsigned char> *out;
    std::vector<unsigned char> blk;
    unsigned int buf;
    int cnt;
    explicit BitWriter(std::vector<unsigned char> *o) : out(o), buf(0), cnt(0) {}
    void flushBlock() {
        if (blk.empty()) return;
        out->push_back((unsigned char)blk.size());
        out->insert(out->end(), blk.begin(), blk.end());
        blk.clear();
    }
    void put(int code, int size) {
        buf |= ((unsigned int)code) << cnt;
        cnt += size;
        while (cnt >= 8) {
            blk.push_back((unsigned char)(buf & 0xFF));
            buf >>= 8;
            cnt -= 8;
            if (blk.size() == 255) flushBlock();
        }
    }
    void finish() {
        if (cnt > 0) { blk.push_back((unsigned char)(buf & 0xFF)); buf = 0; cnt = 0; }
        flushBlock();
        out->push_back(0);   // block terminator
    }
};

inline void lzw(const std::vector<unsigned char> &idx, int minCode, std::vector<unsigned char> *out)
{
    const int clear = 1 << minCode;
    const int eoi   = clear + 1;
    int codeSize = minCode + 1;
    int next = eoi + 1;
    std::map<unsigned int, int> dict;
    BitWriter w(out);
    w.put(clear, codeSize);
    if (idx.empty()) { w.put(eoi, codeSize); w.finish(); return; }
    int prefix = idx[0];
    for (size_t i = 1; i < idx.size(); ++i) {
        const int c = idx[i];
        const unsigned int key = ((unsigned int)prefix << 8) | (unsigned int)c;
        std::map<unsigned int, int>::const_iterator it = dict.find(key);
        if (it != dict.end()) {
            prefix = it->second;
        } else {
            w.put(prefix, codeSize);
            if (next < 4096) {
                dict[key] = next++;
                if (next > (1 << codeSize) && codeSize < 12) ++codeSize;
            } else {
                w.put(clear, codeSize);
                dict.clear();
                codeSize = minCode + 1;
                next = eoi + 1;
            }
            prefix = c;
        }
    }
    w.put(prefix, codeSize);
    w.put(eoi, codeSize);
    w.finish();
}

inline int bin15(unsigned char r, unsigned char g, unsigned char b)
{
    return ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3);
}

} // namespace detail

// rgba = w*h*4 bytes, R,G,B,A (not premultiplied). Pixels with alpha < 128 become transparent.
// Returns the GIF bytes, or an empty vector on bad input.
inline std::vector<unsigned char> encode(const unsigned char *rgba, int w, int h)
{
    std::vector<unsigned char> gif;
    if (!rgba || w <= 0 || h <= 0 || w > 65535 || h > 65535) return gif;
    const size_t npix = (size_t)w * (size_t)h;

    // 1) distinct opaque colours
    std::map<unsigned int, int> exact;   // 0xRRGGBB -> count
    bool hasTransparent = false;
    for (size_t i = 0; i < npix; ++i) {
        const unsigned char *p = rgba + i * 4;
        if (p[3] < 128) { hasTransparent = true; continue; }
        const unsigned int k = ((unsigned int)p[0] << 16) | ((unsigned int)p[1] << 8) | p[2];
        ++exact[k];
    }

    // 2) palette (index 0 = transparent when needed)
    const int maxColors = hasTransparent ? 255 : 256;
    std::vector<unsigned int> pal;
    std::map<unsigned int, int> palIndex;   // exact colour -> palette index
    const int base = hasTransparent ? 1 : 0;
    bool quantized = false;
    if ((int)exact.size() <= maxColors) {
        for (std::map<unsigned int, int>::const_iterator it = exact.begin(); it != exact.end(); ++it) {
            palIndex[it->first] = base + (int)pal.size();
            pal.push_back(it->first);
        }
    } else {
        // Popularity quantiser over 5-bit-per-channel bins: the most used bins become the palette,
        // every other colour maps to the nearest of them.
        quantized = true;
        std::map<int, unsigned long> binCount;
        std::map<int, unsigned long> binR, binG, binB;
        for (std::map<unsigned int, int>::const_iterator it = exact.begin(); it != exact.end(); ++it) {
            const unsigned char r = (unsigned char)(it->first >> 16), g = (unsigned char)(it->first >> 8),
                                b = (unsigned char)it->first;
            const int bn = detail::bin15(r, g, b);
            binCount[bn] += it->second;
            binR[bn] += (unsigned long)r * it->second;
            binG[bn] += (unsigned long)g * it->second;
            binB[bn] += (unsigned long)b * it->second;
        }
        std::multimap<unsigned long, int> byCount;   // count -> bin
        for (std::map<int, unsigned long>::const_iterator it = binCount.begin(); it != binCount.end(); ++it)
            byCount.insert(std::make_pair(it->second, it->first));
        for (std::multimap<unsigned long, int>::reverse_iterator it = byCount.rbegin();
             it != byCount.rend() && (int)pal.size() < maxColors; ++it) {
            const int bn = it->second;
            const unsigned long n = binCount[bn];
            const unsigned int r = (unsigned int)(binR[bn] / n), g = (unsigned int)(binG[bn] / n),
                               b = (unsigned int)(binB[bn] / n);
            pal.push_back((r << 16) | (g << 8) | b);
        }
    }
    if (pal.empty() && !hasTransparent) pal.push_back(0);
    const int nEntries = (int)pal.size() + base;
    int bits = 1;
    while ((1 << bits) < nEntries) ++bits;
    const int tableSize = 1 << bits;

    // 3) indices
    std::vector<unsigned char> idx(npix);
    std::map<int, int> binCache;   // for the quantised case: 15-bit colour -> nearest palette index
    for (size_t i = 0; i < npix; ++i) {
        const unsigned char *p = rgba + i * 4;
        if (p[3] < 128) { idx[i] = 0; continue; }
        const unsigned int k = ((unsigned int)p[0] << 16) | ((unsigned int)p[1] << 8) | p[2];
        if (!quantized) { idx[i] = (unsigned char)palIndex[k]; continue; }
        const int bn = detail::bin15(p[0], p[1], p[2]);
        std::map<int, int>::const_iterator ci = binCache.find(bn);
        if (ci != binCache.end()) { idx[i] = (unsigned char)ci->second; continue; }
        int best = base; long bestD = -1;
        for (size_t c = 0; c < pal.size(); ++c) {
            const long dr = (long)p[0] - (long)((pal[c] >> 16) & 0xFF);
            const long dg = (long)p[1] - (long)((pal[c] >> 8) & 0xFF);
            const long db = (long)p[2] - (long)(pal[c] & 0xFF);
            const long d = dr * dr + dg * dg + db * db;
            if (bestD < 0 || d < bestD) { bestD = d; best = base + (int)c; }
        }
        binCache[bn] = best;
        idx[i] = (unsigned char)best;
    }

    // 4) write the file
    const char *sig = "GIF89a";
    for (int i = 0; i < 6; ++i) gif.push_back((unsigned char)sig[i]);
    gif.push_back((unsigned char)(w & 0xFF)); gif.push_back((unsigned char)(w >> 8));
    gif.push_back((unsigned char)(h & 0xFF)); gif.push_back((unsigned char)(h >> 8));
    gif.push_back((unsigned char)(0x80 | 0x70 | (bits - 1)));   // global table, 8-bit colour resolution
    gif.push_back(0);   // background index
    gif.push_back(0);   // pixel aspect ratio
    for (int i = 0; i < tableSize; ++i) {
        unsigned int c = 0;
        if (i >= base && (i - base) < (int)pal.size()) c = pal[i - base];
        gif.push_back((unsigned char)((c >> 16) & 0xFF));
        gif.push_back((unsigned char)((c >> 8) & 0xFF));
        gif.push_back((unsigned char)(c & 0xFF));
    }
    // graphic control extension: transparency index 0, restore to background
    gif.push_back(0x21); gif.push_back(0xF9); gif.push_back(4);
    gif.push_back((unsigned char)((hasTransparent ? 0x01 : 0x00) | 0x08));
    gif.push_back(0); gif.push_back(0);   // delay
    gif.push_back(0);                     // transparent index
    gif.push_back(0);                     // terminator
    // image descriptor
    gif.push_back(0x2C);
    gif.push_back(0); gif.push_back(0); gif.push_back(0); gif.push_back(0);
    gif.push_back((unsigned char)(w & 0xFF)); gif.push_back((unsigned char)(w >> 8));
    gif.push_back((unsigned char)(h & 0xFF)); gif.push_back((unsigned char)(h >> 8));
    gif.push_back(0);
    const int minCode = bits < 2 ? 2 : bits;
    gif.push_back((unsigned char)minCode);
    detail::lzw(idx, minCode, &gif);
    gif.push_back(0x3B);
    return gif;
}

} // namespace StaticGif

#endif // ZALO10_STATIC_GIF_HPP
