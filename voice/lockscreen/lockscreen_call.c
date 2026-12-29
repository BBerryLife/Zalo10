/* Adapted for Zalo10 from MessengerX (https://github.com/MN1356/MessengerX), AGPL-3.0.
 * See helper/LICENSE.AGPL-3.0. */
/*
 * z10-lockcall: Native BB10 root lock-screen 1:1 call overlay (libscreen + FreeType).
 *
 * Usage: z10-lockcall <stateFile> <actionFile> <logFile> <parentPid>
 *
 * - Reads /pps/services/navigator/state and /pps/services/backlight/display0/state.
 * - If device is locked/dark, wakes screen via /pps/system/navigator/control + bkltctl.
 * - Creates a fullscreen RGBA8888 overlay window above the Lock Screen (z-order 100000).
 * - Renders BB10 Phone-style OLED call screen with UTF-8 Vietnamese text via FreeType.
 * - Handles touch (MTOUCH) and keyboard (Enter/Space/Esc/Backspace) -> writes <actionFile>.
 * - Triple watchdog: exits on ended/dismissed, parentPid dead, or 65s ringing timeout.
 * - If woken from lock and call ends/times out, immediately locks & dims screen back off.
 */
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include <screen/screen.h>
#include <img/img.h>
#include <ft2build.h>
#include FT_FREETYPE_H

#include "lockcall_icons.h"

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

typedef struct {
    char state[32];
    char caller[160];
    char call_type[24];
    char avatar_path[512];
    char lbl_incoming[96];
    char lbl_connected[96];
    char lbl_answer[48];
    char lbl_decline[48];
    char lbl_hangup[48];
    char lbl_mute[48];
    char lbl_unmute[48];
    char lbl_speaker[48];
    char lbl_video[48];
    char lbl_silence[48];
    char lbl_connecting[48];
    char assets[512];
    int muted;
    int speaker;
    long long connected_ts;
} CallState;

typedef struct {
    int x;
    int y;
    int w;
    int h;
    const char *action;
} RectBtn;

static FILE *g_log = NULL;
static volatile sig_atomic_t g_stop = 0;

static void on_sig(int sig)
{
    (void)sig;
    g_stop = 1;
}

static void logf_msg(const char *fmt, ...)
{
    if (!g_log) {
        return;
    }
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    fprintf(g_log, "[%ld.%03ld] ", (long)(ts.tv_sec % 86400), (long)(ts.tv_nsec / 1000000));
    va_list ap;
    va_start(ap, fmt);
    vfprintf(g_log, fmt, ap);
    va_end(ap);
    fputc('\n', g_log);
    fflush(g_log);
}

static int read_file_buf(const char *path, char *buf, size_t max_len)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        return -1;
    }
    ssize_t n = read(fd, buf, max_len - 1);
    close(fd);
    if (n < 0) {
        return -1;
    }
    buf[n] = '\0';
    return (int)n;
}

static void sanitize_preview(const char *src, char *dst, size_t dst_sz)
{
    size_t j = 0;
    for (size_t i = 0; src[i] != '\0' && j + 1 < dst_sz && i < 160; i++) {
        char c = src[i];
        if (c == '\n' || c == '\r' || c == '\t') {
            dst[j++] = ' ';
        } else if ((unsigned char)c >= 32 && (unsigned char)c < 127) {
            dst[j++] = c;
        }
    }
    dst[j] = '\0';
}

static int is_device_locked_or_dark(void)
{
    char nav_buf[2048];
    char bklt_buf[2048];
    int nav_len = read_file_buf("/pps/services/navigator/state", nav_buf, sizeof(nav_buf));
    if (nav_len > 0) {
        const char *p = strstr(nav_buf, "isDeviceLocked::");
        if (p != NULL) {
            p += strlen("isDeviceLocked::");
            char val[64];
            size_t i = 0;
            while (p[i] != '\0' && p[i] != '\r' && p[i] != '\n' && i + 1 < sizeof(val)) {
                val[i] = p[i];
                i++;
            }
            val[i] = '\0';
            logf_msg("nav isDeviceLocked=%s", val);
            if (val[0] != '\0' && strcmp(val, "notLocked") != 0) {
                logf_msg("lock_state: locked (navigator=%s)", val);
                return 1;
            }
        }
    }
    int bklt_len = read_file_buf("/pps/services/backlight/display0/state", bklt_buf, sizeof(bklt_buf));
    if (bklt_len > 0) {
        const char *bp = strstr(bklt_buf, "CurrentBrightness:n:");
        if (bp != NULL) {
            bp += strlen("CurrentBrightness:n:");
        } else if ((bp = strstr(bklt_buf, "brightness:n:")) != NULL) {
            bp += strlen("brightness:n:");
        } else if ((bp = strstr(bklt_buf, "display:n:")) != NULL) {
            bp += strlen("display:n:");
        }
        if (bp != NULL) {
            double bval = strtod(bp, NULL);
            logf_msg("backlight brightness=%.1f", bval);
            if (bval <= 0.5) {
                logf_msg("lock_state: dark (backlight=%.1f)", bval);
                return 1;
            }
        }
    }
    char nav_prev[161] = "";
    char bklt_prev[161] = "";
    if (nav_len > 0) sanitize_preview(nav_buf, nav_prev, sizeof(nav_prev));
    if (bklt_len > 0) sanitize_preview(bklt_buf, bklt_prev, sizeof(bklt_prev));
    logf_msg("lock_state: unlocked/lit nav='%s' bklt='%s'", nav_prev, bklt_prev);
    return 0;
}

static void write_pps_cmd(const char *path, const char *msg)
{
    int fd = open(path, O_WRONLY | O_NONBLOCK);
    if (fd < 0) {
        logf_msg("pps open %s failed errno=%d (%s)", path, errno, strerror(errno));
        return;
    }
    size_t len = strlen(msg);
    ssize_t nw = write(fd, msg, len);
    close(fd);
    logf_msg("pps write %s '%s' rc=%d errno=%d", path, msg, (int)nw, (nw < 0) ? errno : 0);
}

static void wake_device_screen(void)
{
    write_pps_cmd("/pps/system/navigator/control", "msg::wakeupDevice\n");
    int rc = system("/bin/bkltctl brightness set_brightness display 50 >/dev/null 2>&1");
    logf_msg("wake_device_screen bkltctl rc=%d", rc);
    usleep(150000);
}

static void relock_device_screen(void)
{
    write_pps_cmd("/pps/system/navigator/control", "msg::screenLockDevice\n");
    int rc = system("/bin/bkltctl brightness set_brightness display 0 >/dev/null 2>&1");
    logf_msg("relock_device_screen bkltctl rc=%d", rc);
}

static void request_device_unlock(void)
{
    write_pps_cmd("/pps/system/navigator/control", "msg::requestDeviceUnlock\nid::1\n");
    logf_msg("request_device_unlock pps sent");
}

static void write_action(const char *action_path, const char *action)
{
    FILE *f = fopen(action_path, "w");
    if (!f) {
        logf_msg("write_action open %s failed errno=%d", action_path, errno);
        return;
    }
    fprintf(f, "%s\n", action);
    fclose(f);
    chmod(action_path, 0666);
    logf_msg("action written: %s", action);
}

static void copy_trimmed(char *dst, size_t dst_sz, const char *src)
{
    while (*src == ' ' || *src == '\t') {
        src++;
    }
    size_t len = strlen(src);
    while (len > 0 && (src[len - 1] == '\n' || src[len - 1] == '\r' || src[len - 1] == ' ')) {
        len--;
    }
    if (len >= dst_sz) {
        len = dst_sz - 1;
    }
    memcpy(dst, src, len);
    dst[len] = '\0';
}

static void load_call_state(const char *path, CallState *st)
{
    char buf[2048];
    if (read_file_buf(path, buf, sizeof(buf)) <= 0) {
        return;
    }
    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) {
            *nl = '\0';
        }
        char *eq = strchr(line, '=');
        if (eq) {
            *eq = '\0';
            const char *k = line;
            const char *v = eq + 1;
            if (strcmp(k, "state") == 0) copy_trimmed(st->state, sizeof(st->state), v);
            else if (strcmp(k, "caller") == 0) copy_trimmed(st->caller, sizeof(st->caller), v);
            else if (strcmp(k, "call_type") == 0) copy_trimmed(st->call_type, sizeof(st->call_type), v);
            else if (strcmp(k, "avatar_path") == 0) copy_trimmed(st->avatar_path, sizeof(st->avatar_path), v);
            else if (strcmp(k, "lbl_incoming") == 0) copy_trimmed(st->lbl_incoming, sizeof(st->lbl_incoming), v);
            else if (strcmp(k, "lbl_connected") == 0) copy_trimmed(st->lbl_connected, sizeof(st->lbl_connected), v);
            else if (strcmp(k, "lbl_answer") == 0) copy_trimmed(st->lbl_answer, sizeof(st->lbl_answer), v);
            else if (strcmp(k, "lbl_decline") == 0) copy_trimmed(st->lbl_decline, sizeof(st->lbl_decline), v);
            else if (strcmp(k, "lbl_hangup") == 0) copy_trimmed(st->lbl_hangup, sizeof(st->lbl_hangup), v);
            else if (strcmp(k, "lbl_mute") == 0) copy_trimmed(st->lbl_mute, sizeof(st->lbl_mute), v);
            else if (strcmp(k, "lbl_unmute") == 0) copy_trimmed(st->lbl_unmute, sizeof(st->lbl_unmute), v);
            else if (strcmp(k, "lbl_speaker") == 0) copy_trimmed(st->lbl_speaker, sizeof(st->lbl_speaker), v);
            else if (strcmp(k, "lbl_video") == 0) copy_trimmed(st->lbl_video, sizeof(st->lbl_video), v);
            else if (strcmp(k, "lbl_silence") == 0) copy_trimmed(st->lbl_silence, sizeof(st->lbl_silence), v);
            else if (strcmp(k, "lbl_connecting") == 0) copy_trimmed(st->lbl_connecting, sizeof(st->lbl_connecting), v);
            else if (strcmp(k, "assets") == 0) copy_trimmed(st->assets, sizeof(st->assets), v);
            else if (strcmp(k, "muted") == 0) st->muted = atoi(v);
            else if (strcmp(k, "speaker") == 0) st->speaker = atoi(v);
            else if (strcmp(k, "connected_ts") == 0) st->connected_ts = atoll(v);
        }
        line = nl ? (nl + 1) : NULL;
    }
}

static uint32_t utf8_next(const char **p)
{
    const unsigned char *s = (const unsigned char *)(*p);
    if (*s == 0) return 0;
    if (*s < 0x80) {
        (*p)++;
        return *s;
    }
    if ((*s & 0xE0) == 0xC0 && (s[1] & 0xC0) == 0x80) {
        uint32_t cp = ((uint32_t)(s[0] & 0x1F) << 6) | (uint32_t)(s[1] & 0x3F);
        *p += 2;
        return cp;
    }
    if ((*s & 0xF0) == 0xE0 && (s[1] & 0xC0) == 0x80 && (s[2] & 0xC0) == 0x80) {
        uint32_t cp = ((uint32_t)(s[0] & 0x0F) << 12) | ((uint32_t)(s[1] & 0x3F) << 6) | (uint32_t)(s[2] & 0x3F);
        *p += 3;
        return cp;
    }
    if ((*s & 0xF8) == 0xF0 && (s[1] & 0xC0) == 0x80 && (s[2] & 0xC0) == 0x80 && (s[3] & 0xC0) == 0x80) {
        uint32_t cp = ((uint32_t)(s[0] & 0x07) << 18) | ((uint32_t)(s[1] & 0x3F) << 12) |
                      ((uint32_t)(s[2] & 0x3F) << 6) | (uint32_t)(s[3] & 0x3F);
        *p += 4;
        return cp;
    }
    (*p)++;
    return '?';
}

/* BB10 SCREEN_FORMAT_RGBA8888 is little-endian BGRA bytes (B, G, R, A). */
static inline void blend_pixel(unsigned char *fb, int stride, int w, int h, int x, int y,
                               unsigned char r, unsigned char g, unsigned char b, unsigned char a)
{
    if (x < 0 || y < 0 || x >= w || y >= h || a == 0) {
        return;
    }
    unsigned char *px = fb + y * stride + x * 4;
    if (a == 255) {
        px[0] = b;
        px[1] = g;
        px[2] = r;
        px[3] = 255;
        return;
    }
    unsigned int ia = 255U - a;
    px[0] = (unsigned char)((b * a + px[0] * ia) / 255U);
    px[1] = (unsigned char)((g * a + px[1] * ia) / 255U);
    px[2] = (unsigned char)((r * a + px[2] * ia) / 255U);
    px[3] = 255;
}

static void draw_circle(unsigned char *fb, int stride, int w, int h, int cx, int cy, int rad,
                        unsigned char r, unsigned char g, unsigned char b, unsigned char a)
{
    int x0 = cx - rad - 1;
    int x1 = cx + rad + 1;
    int y0 = cy - rad - 1;
    int y1 = cy + rad + 1;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 >= w) x1 = w - 1;
    if (y1 >= h) y1 = h - 1;
    for (int y = y0; y <= y1; y++) {
        float dy = (float)(y - cy);
        for (int x = x0; x <= x1; x++) {
            float dx = (float)(x - cx);
            float dist = sqrtf(dx * dx + dy * dy);
            if (dist <= (float)rad - 0.5f) {
                blend_pixel(fb, stride, w, h, x, y, r, g, b, a);
            } else if (dist < (float)rad + 0.5f) {
                float cov = (float)rad + 0.5f - dist;
                blend_pixel(fb, stride, w, h, x, y, r, g, b, (unsigned char)(a * cov));
            }
        }
    }
}

static void draw_ring(unsigned char *fb, int stride, int w, int h, int cx, int cy, int rad, int thick,
                      unsigned char r, unsigned char g, unsigned char b, unsigned char a)
{
    float inner = (float)(rad - thick);
    float outer = (float)rad;
    int x0 = cx - rad - 2, x1 = cx + rad + 2;
    int y0 = cy - rad - 2, y1 = cy + rad + 2;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 >= w) x1 = w - 1;
    if (y1 >= h) y1 = h - 1;
    for (int y = y0; y <= y1; y++) {
        float dy = (float)(y - cy);
        for (int x = x0; x <= x1; x++) {
            float dx = (float)(x - cx);
            float dist = sqrtf(dx * dx + dy * dy);
            if (dist >= inner && dist <= outer) {
                blend_pixel(fb, stride, w, h, x, y, r, g, b, a);
            } else if (dist >= inner - 1.0f && dist < inner) {
                blend_pixel(fb, stride, w, h, x, y, r, g, b, (unsigned char)(a * (dist - (inner - 1.0f))));
            } else if (dist > outer && dist <= outer + 1.0f) {
                blend_pixel(fb, stride, w, h, x, y, r, g, b, (unsigned char)(a * (outer + 1.0f - dist)));
            }
        }
    }
}

static void draw_icon_alpha(unsigned char *fb, int stride, int w, int h,
                            const unsigned char *mask, int mw, int mh,
                            int cx, int cy, int size,
                            unsigned char r, unsigned char g, unsigned char b)
{
    if (!mask || mw <= 1 || mh <= 1 || size <= 0) {
        return;
    }
    int x0 = cx - size / 2;
    int y0 = cy - size / 2;
    int dx0 = x0 < 0 ? 0 : x0;
    int dy0 = y0 < 0 ? 0 : y0;
    int dx1 = (x0 + size) > w ? w : (x0 + size);
    int dy1 = (y0 + size) > h ? h : (y0 + size);
    float inv_sz = (size > 1) ? (1.0f / (float)(size - 1)) : 0.0f;
    for (int py = dy0; py < dy1; py++) {
        float sy = (float)(py - y0) * inv_sz * (float)(mh - 1);
        int iy0 = (int)sy;
        if (iy0 >= mh - 1) iy0 = mh - 2;
        float fy = sy - (float)iy0;
        for (int px = dx0; px < dx1; px++) {
            float sx = (float)(px - x0) * inv_sz * (float)(mw - 1);
            int ix0 = (int)sx;
            if (ix0 >= mw - 1) ix0 = mw - 2;
            float fx = sx - (float)ix0;
            float a00 = (float)mask[iy0 * mw + ix0];
            float a10 = (float)mask[iy0 * mw + ix0 + 1];
            float a01 = (float)mask[(iy0 + 1) * mw + ix0];
            float a11 = (float)mask[(iy0 + 1) * mw + ix0 + 1];
            float top = a00 + (a10 - a00) * fx;
            float bot = a01 + (a11 - a01) * fx;
            int alpha = (int)(top + (bot - top) * fy + 0.5f);
            if (alpha > 2) {
                if (alpha > 255) alpha = 255;
                blend_pixel(fb, stride, w, h, px, py, r, g, b, (unsigned char)alpha);
            }
        }
    }
}

static int measure_text_width(FT_Face face, int px_size, const char *text)
{
    if (!face || !text) return 0;
    FT_Set_Pixel_Sizes(face, 0, px_size);
    int width = 0;
    const char *p = text;
    while (*p) {
        uint32_t cp = utf8_next(&p);
        if (cp == 0) break;
        if (FT_Load_Char(face, cp, FT_LOAD_RENDER) == 0) {
            width += (int)(face->glyph->advance.x >> 6);
        }
    }
    return width;
}

static void draw_text_centered(unsigned char *fb, int stride, int w, int h,
                               FT_Face face, int px_size, int cx, int baseline_y,
                               const char *text, unsigned char r, unsigned char g, unsigned char b)
{
    if (!face || !text || !*text) return;
    int tw = measure_text_width(face, px_size, text);
    int pen_x = cx - tw / 2;
    if (pen_x < 16) pen_x = 16;
    FT_Set_Pixel_Sizes(face, 0, px_size);
    const char *p = text;
    while (*p) {
        uint32_t cp = utf8_next(&p);
        if (cp == 0) break;
        if (FT_Load_Char(face, cp, FT_LOAD_RENDER) != 0) continue;
        FT_GlyphSlot slot = face->glyph;
        int gx = pen_x + slot->bitmap_left;
        int gy = baseline_y - slot->bitmap_top;
        for (int row = 0; row < (int)slot->bitmap.rows; row++) {
            for (int col = 0; col < (int)slot->bitmap.width; col++) {
                unsigned char alpha = slot->bitmap.buffer[row * slot->bitmap.pitch + col];
                if (alpha > 0) {
                    blend_pixel(fb, stride, w, h, gx + col, gy + row, r, g, b, alpha);
                }
            }
        }
        pen_x += (int)(slot->advance.x >> 6);
        if (pen_x > w - 16) break;
    }
}

static void make_initials(const char *name, char *out, size_t out_sz)
{
    if (!name || !*name) {
        strncpy(out, "?", out_sz - 1);
        out[out_sz - 1] = '\0';
        return;
    }
    const char *p = name;
    const char *first = NULL;
    const char *last = NULL;
    int in_word = 0;
    while (*p) {
        if (*p == ' ' || *p == '\t') {
            in_word = 0;
            p++;
            continue;
        }
        if (!in_word) {
            if (!first) first = p;
            last = p;
            in_word = 1;
        }
        utf8_next(&p);
    }
    if (!first) {
        strncpy(out, "?", out_sz - 1);
        out[out_sz - 1] = '\0';
        return;
    }
    char *dst = out;
    const char *s1 = first;
    const char *s1_start = s1;
    utf8_next(&s1);
    size_t l1 = (size_t)(s1 - s1_start);
    if (l1 < out_sz - 1) {
        memcpy(dst, s1_start, l1);
        dst += l1;
    }
    if (last && last != first) {
        const char *s2 = last;
        const char *s2_start = s2;
        utf8_next(&s2);
        size_t l2 = (size_t)(s2 - s2_start);
        if ((size_t)(dst - out) + l2 < out_sz - 1) {
            memcpy(dst, s2_start, l2);
            dst += l2;
        }
    }
    *dst = '\0';
}

static int clamp_int(int v, int lo, int hi)
{
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static void fill_rect(unsigned char *fb, int stride, int w, int h,
                      int rx, int ry, int rw, int rh,
                      unsigned char r, unsigned char g, unsigned char b, unsigned char a)
{
    int x0 = rx < 0 ? 0 : rx;
    int y0 = ry < 0 ? 0 : ry;
    int x1 = (rx + rw > w) ? w : (rx + rw);
    int y1 = (ry + rh > h) ? h : (ry + rh);
    if (a == 255) {
        for (int y = y0; y < y1; y++) {
            unsigned char *row = fb + y * stride;
            for (int x = x0; x < x1; x++) {
                row[x * 4 + 0] = b;
                row[x * 4 + 1] = g;
                row[x * 4 + 2] = r;
                row[x * 4 + 3] = 255;
            }
        }
    } else {
        for (int y = y0; y < y1; y++) {
            for (int x = x0; x < x1; x++) {
                blend_pixel(fb, stride, w, h, x, y, r, g, b, a);
            }
        }
    }
}

static float rounded_rect_sdf(float px, float py, float cx, float cy, float hx, float hy, float rad)
{
    float qx = fabsf(px - cx) - (hx - rad);
    float qy = fabsf(py - cy) - (hy - rad);
    float ax = qx > 0.0f ? qx : 0.0f;
    float ay = qy > 0.0f ? qy : 0.0f;
    float inside = qx > qy ? qx : qy;
    if (inside > 0.0f) inside = 0.0f;
    return sqrtf(ax * ax + ay * ay) + inside - rad;
}

static void draw_rounded_rect(unsigned char *fb, int stride, int w, int h,
                              int rx, int ry, int rw, int rh, int rad,
                              unsigned char r, unsigned char g, unsigned char b, unsigned char a)
{
    if (rw <= 0 || rh <= 0) return;
    if (rad > rw / 2) rad = rw / 2;
    if (rad > rh / 2) rad = rh / 2;
    int x0 = rx < 0 ? 0 : rx;
    int y0 = ry < 0 ? 0 : ry;
    int x1 = (rx + rw > w) ? w : (rx + rw);
    int y1 = (ry + rh > h) ? h : (ry + rh);
    float cx = rx + rw * 0.5f;
    float cy = ry + rh * 0.5f;
    float hx = rw * 0.5f;
    float hy = rh * 0.5f;
    float fr = (float)rad;

    for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
            float d = rounded_rect_sdf((float)x + 0.5f, (float)y + 0.5f, cx, cy, hx, hy, fr);
            if (d <= -0.5f) {
                blend_pixel(fb, stride, w, h, x, y, r, g, b, a);
            } else if (d < 0.5f) {
                float cov = 0.5f - d;
                blend_pixel(fb, stride, w, h, x, y, r, g, b, (unsigned char)(a * cov));
            }
        }
    }
}

static void draw_text_left(unsigned char *fb, int stride, int w, int h,
                           FT_Face face, int px_size, int x, int baseline_y,
                           const char *text, unsigned char r, unsigned char g, unsigned char b)
{
    if (!face || !text || !*text) return;
    FT_Set_Pixel_Sizes(face, 0, px_size);
    int pen_x = x;
    const char *p = text;
    while (*p) {
        uint32_t cp = utf8_next(&p);
        if (cp == 0) break;
        if (FT_Load_Char(face, cp, FT_LOAD_RENDER) != 0) continue;
        FT_GlyphSlot slot = face->glyph;
        int gx = pen_x + slot->bitmap_left;
        int gy = baseline_y - slot->bitmap_top;
        for (int row = 0; row < (int)slot->bitmap.rows; row++) {
            for (int col = 0; col < (int)slot->bitmap.width; col++) {
                unsigned char alpha = slot->bitmap.buffer[row * slot->bitmap.pitch + col];
                if (alpha > 0) {
                    blend_pixel(fb, stride, w, h, gx + col, gy + row, r, g, b, alpha);
                }
            }
        }
        pen_x += (int)(slot->advance.x >> 6);
        if (pen_x > w - 12) break;
    }
}

static void draw_text_auto_centered(unsigned char *fb, int stride, int w, int h,
                                    FT_Face face, int px_size, int max_w, int cx, int baseline_y,
                                    const char *text, unsigned char r, unsigned char g, unsigned char b)
{
    if (!face || !text || !*text) return;
    int fit_px = px_size;
    int min_px = (px_size * 60) / 100;
    if (min_px < 14) min_px = 14;
    int tw = measure_text_width(face, fit_px, text);
    while (tw > max_w && fit_px > min_px) {
        fit_px -= 2;
        if (fit_px < min_px) fit_px = min_px;
        tw = measure_text_width(face, fit_px, text);
    }
    int pen_x = cx - tw / 2;
    if (pen_x < 16) pen_x = 16;
    draw_text_left(fb, stride, w, h, face, fit_px, pen_x, baseline_y, text, r, g, b);
}

typedef struct {
    char path[512];
    int w;
    int h;
    unsigned char *bgra;
} LoadedAvatar;

static void free_avatar_image(LoadedAvatar *av)
{
    if (!av) return;
    if (av->bgra) {
        free(av->bgra);
        av->bgra = NULL;
    }
    av->w = 0;
    av->h = 0;
    av->path[0] = '\0';
}

static void load_avatar_image(LoadedAvatar *av, const char *path)
{
    if (!av) return;
    free_avatar_image(av);
    if (!path || !path[0]) return;
    copy_trimmed(av->path, sizeof(av->path), path);

    img_lib_t ilib = NULL;
    if (img_lib_attach(&ilib) != IMG_ERR_OK || !ilib) {
        logf_msg("avatar img_lib_attach failed");
        return;
    }
    img_t img;
    memset(&img, 0, sizeof(img));
    img.flags = IMG_FORMAT;
    img.format = IMG_FMT_PKLE_ARGB8888;
    int rc = img_load_file(ilib, path, NULL, &img);
    if (rc == IMG_ERR_OK && (img.flags & IMG_DIRECT) && img.access.direct.data && img.w > 0 && img.h > 0) {
        size_t row_bytes = (size_t)img.w * 4;
        unsigned char *copy = (unsigned char *)malloc(row_bytes * (size_t)img.h);
        if (copy) {
            for (unsigned y = 0; y < img.h; y++) {
                memcpy(copy + y * row_bytes,
                       img.access.direct.data + (size_t)y * (size_t)img.access.direct.stride,
                       row_bytes);
            }
            av->w = (int)img.w;
            av->h = (int)img.h;
            av->bgra = copy;
            logf_msg("avatar loaded %dx%d from %s", av->w, av->h, path);
        }
    } else {
        logf_msg("avatar load failed rc=%d path=%s", rc, path);
    }
    if ((img.flags & IMG_DIRECT) && img.access.direct.data) {
        free(img.access.direct.data);
    }
    img_lib_detach(ilib);
}

static void draw_avatar_circle(unsigned char *fb, int stride, int w, int h,
                               const LoadedAvatar *av, int cx, int cy, int r)
{
    if (!av || !av->bgra || av->w <= 0 || av->h <= 0 || r <= 0) return;
    int x0 = cx - r - 1, x1 = cx + r + 1;
    int y0 = cy - r - 1, y1 = cy + r + 1;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 >= w) x1 = w - 1;
    if (y1 >= h) y1 = h - 1;
    int src_min = (av->w < av->h) ? av->w : av->h;
    float crop_x = (float)(av->w - src_min) * 0.5f;
    float crop_y = (float)(av->h - src_min) * 0.5f;
    float scale = (float)src_min / (float)(r * 2);
    float rf = (float)r;
    for (int py = y0; py <= y1; py++) {
        float dy = (float)(py - cy);
        float sy = crop_y + (dy + rf) * scale;
        if (sy < 0.0f) sy = 0.0f;
        if (sy > (float)(av->h - 1)) sy = (float)(av->h - 1);
        int iy = (int)sy;
        for (int px = x0; px <= x1; px++) {
            float dx = (float)(px - cx);
            float dist = sqrtf(dx * dx + dy * dy);
            if (dist > rf + 0.5f) continue;
            float cov = 1.0f;
            if (dist > rf - 0.5f) {
                cov = (rf + 0.5f) - dist;
                if (cov < 0.0f) cov = 0.0f;
                if (cov > 1.0f) cov = 1.0f;
            }
            float sx = crop_x + (dx + rf) * scale;
            if (sx < 0.0f) sx = 0.0f;
            if (sx > (float)(av->w - 1)) sx = (float)(av->w - 1);
            int ix = (int)sx;
            const unsigned char *sp = av->bgra + ((size_t)iy * (size_t)av->w + (size_t)ix) * 4;
            unsigned char sa = (unsigned char)((float)sp[3] * cov + 0.5f);
            if (sa > 0) {
                blend_pixel(fb, stride, w, h, px, py, sp[2], sp[1], sp[0], sa);
            }
        }
    }
}

/* ---- Images from the app's own assets, so this screen matches assets/CallScreen.qml ---- */
enum { IM_BG, IM_DEFAULT, IM_ACCEPT, IM_ACCEPT_P, IM_DECLINE, IM_DECLINE_P, IM_MUTE, IM_MUTE_D,
       IM_SPEAKER, IM_SPEAKER_D, IM_END, IM_END_D, IM_COUNT };
static const char *const kImageFiles[IM_COUNT] = {
    "audio_bg.png", "avatar_default_light.png", "accept.png", "accept_pressed.png", "decline.png",
    "decline_pressed.png", "mute_icon.png", "mute_icon_down.png", "speaker_icon.png", "speaker_icon_down.png",
    "end_call_icon.png", "end_call_icon_down.png" };
static LoadedAvatar g_img[IM_COUNT];
static int g_img_tried[IM_COUNT];

static const LoadedAvatar *app_image(const CallState *st, int id)
{
    if (!g_img_tried[id] && st->assets[0]) {
        char path[512];
        snprintf(path, sizeof(path), "%s/%s", st->assets, kImageFiles[id]);
        load_avatar_image(&g_img[id], path);
        g_img_tried[id] = 1;
    }
    return &g_img[id];
}

/* Scales into the box, cropping to keep the aspect ratio (ScalingMethod.AspectFill). */
static void draw_image(unsigned char *fb, int stride, int w, int h, const LoadedAvatar *im,
                       int x, int y, int bw, int bh)
{
    if (!im || !im->bgra || bw <= 0 || bh <= 0) return;
    float sx = (float)bw / im->w, sy = (float)bh / im->h;
    float s = sx > sy ? sx : sy;
    float ox = (im->w - bw / s) * 0.5f, oy = (im->h - bh / s) * 0.5f;
    for (int j = 0; j < bh; j++) {
        int iy = clamp_int((int)(oy + (j + 0.5f) / s), 0, im->h - 1);
        for (int i = 0; i < bw; i++) {
            int ix = clamp_int((int)(ox + (i + 0.5f) / s), 0, im->w - 1);
            const unsigned char *p = im->bgra + ((size_t)iy * im->w + ix) * 4;
            if (p[3]) blend_pixel(fb, stride, w, h, x + i, y + j, p[2], p[1], p[0], p[3]);
        }
    }
}

static void set_button(RectBtn *b, int x, int y, int bw, int bh, const char *action)
{
    b->x = x; b->y = y; b->w = bw; b->h = bh; b->action = action;
}

static void render_frame(unsigned char *fb, int stride, int w, int h,
                         FT_Face face, const CallState *st, const LoadedAvatar *av,
                         int pressed_idx, RectBtn *btns, int *btn_count)
{
    int min_dim = (w < h) ? w : h;
    int ringing = strcmp(st->state, "ringing") == 0;
    int connected = strcmp(st->state, "connected") == 0;
    const char *caller = st->caller[0] ? st->caller : "Zalo";
    int text_px = min_dim / 24;                         /* about FontSize.Medium */

    fill_rect(fb, stride, w, h, 0, 0, w, h, 0, 0, 0, 255);
    draw_image(fb, stride, w, h, app_image(st, IM_BG), 0, 0, w, h);

    if (ringing) {
        /* Square avatar slightly above centre, name and "Incoming Zalo call" below. */
        int side = (int)(w * 0.40f);
        int name_px = min_dim / 14;
        int gap = min_dim / 30;
        int top = (h - (side + gap + name_px + text_px * 2)) / 2 - (int)((w == h ? w : h) * 0.08f);
        if (top < h / 14) top = h / 14;
        draw_image(fb, stride, w, h, app_image(st, IM_DEFAULT), (w - side) / 2, top, side, side);
        if (av && av->bgra) draw_image(fb, stride, w, h, av, (w - side) / 2, top, side, side);
        int name_y = top + side + gap + name_px;
        draw_text_auto_centered(fb, stride, w, h, face, name_px, (int)(w * 0.92f), w / 2, name_y,
                                caller, 255, 255, 255);
        draw_text_centered(fb, stride, w, h, face, text_px, w / 2, name_y + text_px * 3 / 2,
                           st->lbl_incoming[0] ? st->lbl_incoming : "Incoming Zalo call", 200, 220, 242);

        int bs = (int)(w * 0.19f);
        int by = h - bs - (int)((w == h ? w : h) * 0.06f);
        int ax = (int)(w * 0.14f), dx = w - ax - bs;
        draw_image(fb, stride, w, h, app_image(st, pressed_idx == 0 ? IM_ACCEPT_P : IM_ACCEPT), ax, by, bs, bs);
        draw_image(fb, stride, w, h, app_image(st, pressed_idx == 1 ? IM_DECLINE_P : IM_DECLINE), dx, by, bs, bs);
        set_button(&btns[0], ax, by, bs, bs, "accept");
        set_button(&btns[1], dx, by, bs, bs, "decline");

        /* Silence button, top right. */
        int sw = (int)(w * 0.28f), sh = min_dim / 11;
        int sx = w - sw - min_dim / 36, sy = min_dim / 36;
        int shade = pressed_idx == 2 ? 100 : 56;
        draw_rounded_rect(fb, stride, w, h, sx, sy, sw, sh, 6, shade, shade, shade, 230);
        draw_text_centered(fb, stride, w, h, face, text_px, sx + sw / 2, sy + sh / 2 + text_px * 35 / 100,
                           st->lbl_silence[0] ? st->lbl_silence : "Silence", 255, 255, 255);
        set_button(&btns[2], sx, sy, sw, sh, "silence");
        *btn_count = 3;
        return;
    }

    /* Active / connecting: name in big text, left aligned at 42% height, then the timer or state. */
    int left = (int)(w * 0.04f);
    int big_px = min_dim / 11;
    int y = (int)((w == h ? w : h) * 0.42f) + big_px;
    draw_text_left(fb, stride, w, h, face, big_px, left, y, caller, 255, 255, 255);
    char line[64];
    if (connected) {
        long long t = st->connected_ts > 0 ? (long long)time(NULL) - st->connected_ts : 0;
        if (t < 0) t = 0;
        snprintf(line, sizeof(line), "%lld:%02lld", t / 60, t % 60);
    } else {
        snprintf(line, sizeof(line), "%s", st->lbl_connecting[0] ? st->lbl_connecting : "Connecting...");
    }
    draw_text_left(fb, stride, w, h, face, text_px, left, y + text_px * 2, line, 200, 220, 242);

    /* Bottom row: mute, speaker ... video, end call. */
    int bs = min_dim / 7, pad = min_dim / 45, by = h - bs - pad;
    const LoadedAvatar *end = app_image(st, pressed_idx == 3 ? IM_END_D : IM_END);
    int ew = end->bgra && end->h > 0 ? bs * end->w / end->h : bs;     /* the End picture is wider than tall */
    int mx = pad, spx = mx + bs + pad, ex = w - pad - ew, vx = ex - bs - pad;
    draw_image(fb, stride, w, h, app_image(st, (st->muted || pressed_idx == 0) ? IM_MUTE_D : IM_MUTE), mx, by, bs, bs);
    draw_image(fb, stride, w, h, app_image(st, (st->speaker || pressed_idx == 1) ? IM_SPEAKER_D : IM_SPEAKER), spx, by, bs, bs);
    draw_icon_alpha(fb, stride, w, h, kIconVideoCall, LOCKCALL_ICON_SIZE, LOCKCALL_ICON_SIZE,
                    vx + bs / 2, by + bs / 2, bs * 6 / 10, 255, 255, 255);
    draw_image(fb, stride, w, h, end, ex, by, ew, bs);
    set_button(&btns[0], mx, by, bs, bs, "mute");
    set_button(&btns[1], spx, by, bs, bs, "speaker");
    set_button(&btns[2], vx, by, bs, bs, "video");
    set_button(&btns[3], ex, by, ew, bs, "hangup");
    *btn_count = 4;
}

static int hit_button(const RectBtn *btns, int count, int x, int y)
{
    const int pad = 12;
    for (int i = 0; i < count; i++) {
        if (x >= btns[i].x - pad && x <= btns[i].x + btns[i].w + pad &&
            y >= btns[i].y - pad && y <= btns[i].y + btns[i].h + pad) {
            return i;
        }
    }
    return -1;
}

static FT_Face load_bb10_font(FT_Library ft)
{
    const char *paths[] = {
        "/usr/fonts/font_repository/monotype/SlatePro-Regular.ttf",
        "/usr/fonts/font_repository/monotype/SlatePro-Medium.ttf",
        "/usr/fonts/font_repository/monotype/SlatePro-Light.ttf",
        "/usr/fonts/font_repository/dejavu/DejaVuSans.ttf",
        NULL
    };
    FT_Face face = NULL;
    for (int i = 0; paths[i]; i++) {
        if (FT_New_Face(ft, paths[i], 0, &face) == 0 && face) {
            logf_msg("loaded font: %s", paths[i]);
            return face;
        }
    }
    logf_msg("WARNING: no font loaded");
    return NULL;
}

static int raise_overlay_above_all(screen_context_t ctx, screen_display_t disp, screen_window_t win, int log_details)
{
    int max_z = 1000000;
    int win_count = 0;
    if (screen_get_context_property_iv(ctx, SCREEN_PROPERTY_WINDOW_COUNT, &win_count) == 0 && win_count > 0) {
        screen_window_t *wins = (screen_window_t *)calloc((size_t)win_count, sizeof(screen_window_t));
        if (wins) {
            if (screen_get_context_property_pv(ctx, SCREEN_PROPERTY_WINDOWS, (void **)wins) == 0) {
                int logged = 0;
                for (int i = 0; i < win_count; i++) {
                    if (!wins[i] || wins[i] == win) continue;
                    int vis = 0, wz = 0;
                    screen_get_window_property_iv(wins[i], SCREEN_PROPERTY_VISIBLE, &vis);
                    screen_get_window_property_iv(wins[i], SCREEN_PROPERTY_ZORDER, &wz);
                    if (vis) {
                        if (wz > max_z) max_z = wz;
                        if (log_details && logged < 6) {
                            char id_buf[64] = "";
                            char cls_buf[64] = "";
                            screen_get_window_property_cv(wins[i], SCREEN_PROPERTY_ID_STRING, sizeof(id_buf), id_buf);
                            screen_get_window_property_cv(wins[i], SCREEN_PROPERTY_CLASS, sizeof(cls_buf), cls_buf);
                            logf_msg("vis_win[%d] id='%s' class='%s' z=%d", logged, id_buf, cls_buf, wz);
                            logged++;
                        }
                    }
                }
            }
            free(wins);
        }
    }
    if (log_details) {
        int cur_vis = -1, cur_z = -1;
        screen_get_window_property_iv(win, SCREEN_PROPERTY_VISIBLE, &cur_vis);
        screen_get_window_property_iv(win, SCREEN_PROPERTY_ZORDER, &cur_z);
        logf_msg("win_check count=%d max_z=%d self_vis=%d self_z=%d", win_count, max_z, cur_vis, cur_z);
    }

    int target_z = (max_z < 2000000000) ? (max_z + 100) : max_z;
    int visible = 1;
    int alpha = 255;
    int transp = SCREEN_TRANSPARENCY_NONE;
    int sens = SCREEN_SENSITIVITY_ALWAYS;

    int zrc = screen_set_window_property_iv(win, SCREEN_PROPERTY_ZORDER, &target_z);
    int vrc = screen_set_window_property_iv(win, SCREEN_PROPERTY_VISIBLE, &visible);
    screen_set_window_property_iv(win, SCREEN_PROPERTY_GLOBAL_ALPHA, &alpha);
    screen_set_window_property_iv(win, SCREEN_PROPERTY_TRANSPARENCY, &transp);
    screen_set_window_property_iv(win, SCREEN_PROPERTY_SENSITIVITY, &sens);
    int frc = -1;
    if (disp != NULL) {
        frc = screen_set_display_property_pv(disp, SCREEN_PROPERTY_FOCUS, (void **)&win);
    }
    screen_flush_context(ctx, 0);
    if (log_details) {
        logf_msg("raised overlay target_z=%d zrc=%d vrc=%d frc=%d", target_z, zrc, vrc, frc);
    }
    return target_z;
}

int main(int argc, char *argv[])
{
    if (argc < 5) {
        fprintf(stderr, "usage: z10-lockcall <stateFile> <actionFile> <logFile> <parentPid>\n");
        return 2;
    }
    const char *state_path = argv[1];
    const char *action_path = argv[2];
    const char *log_path = argv[3];
    pid_t parent_pid = (pid_t)atoi(argv[4]);

    signal(SIGTERM, on_sig);
    signal(SIGINT, on_sig);

    g_log = fopen(log_path, "a");
    if (g_log) {
        chmod(log_path, 0666);
    }
    logf_msg("z10-lockcall start pid=%ld parent=%ld", (long)getpid(), (long)parent_pid);

    int woke_from_lock = is_device_locked_or_dark();
    if (woke_from_lock) {
        wake_device_screen();
    }

    CallState st;
    memset(&st, 0, sizeof(st));
    strncpy(st.state, "ringing", sizeof(st.state) - 1);
    load_call_state(state_path, &st);

    screen_context_t ctx = NULL;
    int rc = screen_create_context(&ctx, SCREEN_WINDOW_MANAGER_CONTEXT);
    if (rc != 0 || !ctx) {
        logf_msg("SCREEN_WINDOW_MANAGER_CONTEXT failed rc=%d errno=%d, trying APP context", rc, errno);
        rc = screen_create_context(&ctx, SCREEN_APPLICATION_CONTEXT);
        if (rc != 0 || !ctx) {
            logf_msg("screen_create_context failed rc=%d errno=%d", rc, errno);
            if (woke_from_lock) relock_device_screen();
            if (g_log) fclose(g_log);
            return 1;
        }
    }

    screen_window_t win = NULL;
    rc = screen_create_window_type(&win, ctx, SCREEN_APPLICATION_WINDOW);
    if (rc != 0 || !win) {
        logf_msg("screen_create_window_type failed rc=%d errno=%d", rc, errno);
        screen_destroy_context(ctx);
        if (woke_from_lock) relock_device_screen();
        if (g_log) fclose(g_log);
        return 1;
    }

    int display_count = 0;
    screen_display_t primary_disp = NULL;
    screen_get_context_property_iv(ctx, SCREEN_PROPERTY_DISPLAY_COUNT, &display_count);
    int size[2] = {720, 720};
    if (display_count > 0) {
        screen_display_t *displays = (screen_display_t *)calloc((size_t)display_count, sizeof(screen_display_t));
        if (displays) {
            screen_get_context_property_pv(ctx, SCREEN_PROPERTY_DISPLAYS, (void **)displays);
            primary_disp = displays[0];
            screen_set_window_property_pv(win, SCREEN_PROPERTY_DISPLAY, (void **)&displays[0]);
            screen_get_display_property_iv(displays[0], SCREEN_PROPERTY_SIZE, size);
            free(displays);
        }
    }
    int w = size[0] > 0 ? size[0] : 720;
    int h = size[1] > 0 ? size[1] : 720;
    logf_msg("overlay display size=%dx%d", w, h);

    int usage = SCREEN_USAGE_WRITE | SCREEN_USAGE_NATIVE;
    int format = SCREEN_FORMAT_RGBA8888;
    int zorder = 100000;
    int visible = 1;
    int sens = SCREEN_SENSITIVITY_ALWAYS;
    int pos[2] = {0, 0};

    screen_set_window_property_iv(win, SCREEN_PROPERTY_USAGE, &usage);
    screen_set_window_property_iv(win, SCREEN_PROPERTY_FORMAT, &format);
    screen_set_window_property_iv(win, SCREEN_PROPERTY_SIZE, size);
    screen_set_window_property_iv(win, SCREEN_PROPERTY_BUFFER_SIZE, size);
    screen_set_window_property_iv(win, SCREEN_PROPERTY_POSITION, pos);
    int zrc = screen_set_window_property_iv(win, SCREEN_PROPERTY_ZORDER, &zorder);
    logf_msg("set zorder=%d rc=%d errno=%d", zorder, zrc, (zrc != 0) ? errno : 0);
    screen_set_window_property_iv(win, SCREEN_PROPERTY_SENSITIVITY, &sens);
#ifdef SCREEN_IDLE_MODE_KEEP_AWAKE
    int idle_mode = SCREEN_IDLE_MODE_KEEP_AWAKE;
    screen_set_window_property_iv(win, SCREEN_PROPERTY_IDLE_MODE, &idle_mode);
#endif
    screen_set_window_property_iv(win, SCREEN_PROPERTY_VISIBLE, &visible);

    rc = screen_create_window_buffers(win, 2);
    if (rc != 0) {
        logf_msg("screen_create_window_buffers failed rc=%d errno=%d", rc, errno);
        screen_destroy_window(win);
        screen_destroy_context(ctx);
        if (woke_from_lock) relock_device_screen();
        if (g_log) fclose(g_log);
        return 1;
    }

    FT_Library ft = NULL;
    FT_Face face = NULL;
    if (FT_Init_FreeType(&ft) == 0 && ft) {
        face = load_bb10_font(ft);
    }

    screen_event_t ev = NULL;
    screen_create_event(&ev);

    RectBtn btns[8];
    LoadedAvatar av;
    memset(&av, 0, sizeof(av));
    if (st.avatar_path[0]) {
        load_avatar_image(&av, st.avatar_path);
    }
    int btn_count = 0;
    int pressed_idx = -1;
    int dirty = 1;
    int first_post_logged = 0;
    int target_z = 1000000;
    int wake_repaint_done = woke_from_lock ? 0 : 1;
    long last_raise_ms = 0;
    long last_unlock_check_ms = 0;
    struct timespec start_mono;
    clock_gettime(CLOCK_MONOTONIC, &start_mono);
    time_t start_time = time(NULL);
    time_t last_sec = 0;
    int dirty_rect[4] = {0, 0, w, h};

    while (!g_stop) {
        /* Watchdog 1: parent Headless alive? */
        if (parent_pid > 1 && kill(parent_pid, 0) != 0 && errno == ESRCH) {
            logf_msg("watchdog: parent %ld exited", (long)parent_pid);
            break;
        }

        /* Reload call state */
        CallState prev = st;
        load_call_state(state_path, &st);
        if (strcmp(st.state, "ui_foreground") == 0) {
            logf_msg("state=ui_foreground -> closing overlay without relock");
            woke_from_lock = 0;
            break;
        }
        if (strcmp(st.state, "unlock") == 0) {
            request_device_unlock();
            woke_from_lock = 0;
            break;
        }
        if (strcmp(st.state, "ended") == 0 || strcmp(st.state, "dismissed") == 0) {
            logf_msg("state=%s -> closing overlay", st.state);
            break;
        }
        /* Watchdog 2: 65s ringing timeout */
        if (strcmp(st.state, "ringing") == 0 && (time(NULL) - start_time) > 65) {
            logf_msg("watchdog: ringing timeout 65s");
            break;
        }
        if (strcmp(st.state, prev.state) != 0 ||
            strcmp(st.caller, prev.caller) != 0 ||
            strcmp(st.avatar_path, prev.avatar_path) != 0 ||
            st.muted != prev.muted ||
            st.speaker != prev.speaker) {
            if (strcmp(st.avatar_path, av.path) != 0) {
                load_avatar_image(&av, st.avatar_path);
            }
            dirty = 1;
        }
        time_t now = time(NULL);
        if (strcmp(st.state, "connected") == 0 && now != last_sec) {
            last_sec = now;
            dirty = 1;
        }
        struct timespec cur_mono;
        clock_gettime(CLOCK_MONOTONIC, &cur_mono);
        long elapsed_ms = (long)(cur_mono.tv_sec - start_mono.tv_sec) * 1000L +
                          (long)(cur_mono.tv_nsec - start_mono.tv_nsec) / 1000000L;
        if (woke_from_lock && (elapsed_ms - last_unlock_check_ms) >= 1000) {
            last_unlock_check_ms = elapsed_ms;
            char nav_buf[2048];
            if (read_file_buf("/pps/services/navigator/state", nav_buf, sizeof(nav_buf)) > 0) {
                if (strstr(nav_buf, "isDeviceLocked::notLocked") != NULL) {
                    logf_msg("device unlocked manually -> clearing woke_from_lock");
                    woke_from_lock = 0;
                }
            }
        }
        if (!wake_repaint_done && elapsed_ms >= 350) {
            wake_repaint_done = 1;
            target_z = raise_overlay_above_all(ctx, primary_disp, win, 1);
            last_raise_ms = elapsed_ms;
            dirty = 1;
        } else if (first_post_logged && (elapsed_ms - last_raise_ms) >= 200) {
            int cur_vis = 0, cur_z = 0;
            screen_get_window_property_iv(win, SCREEN_PROPERTY_VISIBLE, &cur_vis);
            screen_get_window_property_iv(win, SCREEN_PROPERTY_ZORDER, &cur_z);
            if (cur_vis != 1 || cur_z < target_z) {
                target_z = raise_overlay_above_all(ctx, primary_disp, win, 0);
                last_raise_ms = elapsed_ms;
                dirty = 1;
            }
        }

        if (dirty) {
            screen_buffer_t bufs[2];
            if (screen_get_window_property_pv(win, SCREEN_PROPERTY_RENDER_BUFFERS, (void **)bufs) == 0) {
                unsigned char *ptr = NULL;
                int stride = 0;
                if (screen_get_buffer_property_pv(bufs[0], SCREEN_PROPERTY_POINTER, (void **)&ptr) == 0 &&
                    screen_get_buffer_property_iv(bufs[0], SCREEN_PROPERTY_STRIDE, &stride) == 0 && ptr) {
                    render_frame(ptr, stride, w, h, face, &st, &av, pressed_idx, btns, &btn_count);
                    int prc = screen_post_window(win, bufs[0], 1, dirty_rect, 0);
                    if (!first_post_logged) {
                        first_post_logged = 1;
                        logf_msg("first frame posted rc=%d errno=%d", prc, (prc != 0) ? errno : 0);
                        target_z = raise_overlay_above_all(ctx, primary_disp, win, 1);
                        last_raise_ms = elapsed_ms;
                    }
                    dirty = 0;
                }
            }
        }

        /* Drain pending Screen events with 120ms wait */
        while (screen_get_event(ctx, ev, 120000000ULL) == 0) {
            int ev_type = SCREEN_EVENT_NONE;
            screen_get_event_property_iv(ev, SCREEN_PROPERTY_TYPE, &ev_type);
            if (ev_type == SCREEN_EVENT_NONE) {
                break;
            }
            if (ev_type == SCREEN_EVENT_MTOUCH_TOUCH || ev_type == SCREEN_EVENT_MTOUCH_RELEASE) {
                int tpos[2] = {0, 0};
                screen_get_event_property_iv(ev, SCREEN_PROPERTY_SOURCE_POSITION, tpos);
                int hit = hit_button(btns, btn_count, tpos[0], tpos[1]);
                if (ev_type == SCREEN_EVENT_MTOUCH_TOUCH) {
                    if (hit != pressed_idx) {
                        pressed_idx = hit;
                        dirty = 1;
                    }
                } else {
                    if (hit >= 0 && hit < btn_count) {
                        write_action(action_path, btns[hit].action);
                        if (strcmp(btns[hit].action, "decline") == 0 || strcmp(btns[hit].action, "hangup") == 0) {
                            g_stop = 1;
                        } else if (strcmp(btns[hit].action, "video") == 0) {
                            request_device_unlock();
                            woke_from_lock = 0;
                            g_stop = 1;
                        }
                    }
                    if (pressed_idx != -1) {
                        pressed_idx = -1;
                        dirty = 1;
                    }
                }
            } else if (ev_type == SCREEN_EVENT_KEYBOARD) {
                int flags = 0;
                int sym = 0;
                screen_get_event_property_iv(ev, SCREEN_PROPERTY_FLAGS, &flags);
                screen_get_event_property_iv(ev, SCREEN_PROPERTY_SYM, &sym);
                if (flags & 1) { /* key down */
                    int low = sym & 0xFF;
                    if (strcmp(st.state, "ringing") == 0 && (low == 0x0D || low == ' ')) {
                        write_action(action_path, "accept");
                    } else if (low == 0x1B || low == 0x08) {
                        write_action(action_path, strcmp(st.state, "connected") == 0 ? "hangup" : "decline");
                        g_stop = 1;
                    }
                }
            }
        }
    }

    free_avatar_image(&av);
    if (ev) screen_destroy_event(ev);
    if (face) FT_Done_Face(face);
    if (ft) FT_Done_FreeType(ft);
    screen_destroy_window(win);
    screen_destroy_context(ctx);

    if (woke_from_lock) {
        relock_device_screen();
    }
    logf_msg("z10-lockcall exit woke=%d", woke_from_lock);
    if (g_log) fclose(g_log);
    return 0;
}
