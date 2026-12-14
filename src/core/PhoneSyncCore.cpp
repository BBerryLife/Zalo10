#include "core/PhoneSyncCore.hpp"

#include <openssl/evp.h>
#include <openssl/rsa.h>
#include <openssl/bn.h>
#include <openssl/x509.h>
#include <openssl/ssl.h>
#include <openssl/err.h>
#include <zlib.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/select.h>
#include <sys/time.h>
#include <netdb.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

#define XZ_USE_CRC64
extern "C" {
#include "third_party/xz/xz.h"
}

namespace PhoneSyncCore {

static const size_t CHUNK_SIZE = 64 * 1024;
static const unsigned char TLV_MARKER[8] = { 0, 0, 0, 2, 0, 0, 0, 0x20 };
static const unsigned char XZ_MAGIC[6]   = { 0xfd, 0x37, 0x7a, 0x58, 0x5a, 0x00 };
static const char SQLITE_MAGIC[16]       = { 'S','Q','L','i','t','e',' ','f','o','r','m','a','t',' ','3','\0' };

static long findBytes(const std::string &hay, const unsigned char *needle, size_t n, size_t from)
{
    if (hay.size() < n || from > hay.size() - n) return -1;
    for (size_t i = from; i + n <= hay.size(); ++i) {
        if (memcmp(hay.data() + i, needle, n) == 0) return (long)i;
    }
    return -1;
}

static long fileSizeOf(FILE *f)
{
    if (fseek(f, 0, SEEK_END) != 0) return -1;
    return ftell(f);
}

// First position >= from where needle (n <= 16) starts in the file, or -1.
static long findInFile(FILE *f, const unsigned char *needle, size_t n, long from)
{
    std::vector<unsigned char> buf(CHUNK_SIZE);
    if (fseek(f, from, SEEK_SET) != 0) return -1;
    long base = from;                 // file position of buf[0]
    size_t have = 0;
    for (;;) {
        size_t got = fread(&buf[0] + have, 1, buf.size() - have, f);
        have += got;
        for (size_t i = 0; i + n <= have; ++i)
            if (buf[i] == needle[0] && memcmp(&buf[i], needle, n) == 0) return base + (long)i;
        if (got == 0) return -1;
        // Keep the last n-1 bytes: a match may straddle two reads.
        size_t keep = have < n - 1 ? have : n - 1;
        memmove(&buf[0], &buf[0] + have - keep, keep);
        base += (long)(have - keep);
        have = keep;
    }
}

std::string toHex(const std::string &bytes)
{
    static const char *H = "0123456789abcdef";
    std::string out;
    out.reserve(bytes.size() * 2);
    for (size_t i = 0; i < bytes.size(); ++i) {
        unsigned char c = (unsigned char)bytes[i];
        out += H[c >> 4];
        out += H[c & 15];
    }
    return out;
}

bool deriveAesKey(const std::string &keyHex, unsigned char key[32])
{
    if (keyHex.size() < 32) return false;
    for (int i = 0; i < 32; ++i) {
        char c = keyHex[i];
        if (c >= 'a' && c <= 'z') c = (char)(c - 'a' + 'A');
        key[i] = (unsigned char)c;
    }
    return true;
}

bool decryptDbCryptFile(const std::string &inPath, const std::string &outPath, const std::string &aesKeyHex,
                        bool &footerFound, std::string &err)
{
    unsigned char key[32];
    footerFound = false;
    if (!deriveAesKey(aesKeyHex, key)) { err = "aes key too short"; return false; }

    FILE *in = fopen(inPath.c_str(), "rb");
    if (!in) { err = "cannot open the downloaded file"; return false; }
    long total = fileSizeOf(in);
    if (total <= 0) { err = "downloaded file is empty"; fclose(in); return false; }

    long tailStart = total > 4096 ? total - 4096 : 0;
    std::string tail((size_t)(total - tailStart), '\0');
    if (fseek(in, tailStart, SEEK_SET) != 0 || fread(&tail[0], 1, tail.size(), in) != tail.size()) {
        err = "cannot read the downloaded file"; fclose(in); return false;
    }
    long tlv = findBytes(tail, TLV_MARKER, sizeof(TLV_MARKER), 0);
    footerFound = (tlv >= 0);
    size_t encLen = footerFound ? ((size_t)(tailStart + tlv) / 16) * 16 : ((size_t)total / 16) * 16;

    FILE *out = fopen(outPath.c_str(), "wb");
    EVP_CIPHER_CTX *ctx = EVP_CIPHER_CTX_new();
    if (!out || !ctx) {
        err = "cannot write temporary file";
        if (out) fclose(out);
        if (ctx) EVP_CIPHER_CTX_free(ctx);
        fclose(in);
        return false;
    }

    // Every 64 KB block is its own AES-CBC message with a zero IV, so one block in memory is enough.
    std::vector<unsigned char> enc(CHUNK_SIZE), dec(CHUNK_SIZE + 16);
    unsigned char iv[16];
    bool ok = (fseek(in, 0, SEEK_SET) == 0);
    size_t off = 0;
    while (ok && off < encLen) {
        size_t n = encLen - off < CHUNK_SIZE ? encLen - off : CHUNK_SIZE;
        if (fread(&enc[0], 1, n, in) != n) { err = "cannot read the downloaded file"; ok = false; break; }
        memset(iv, 0, sizeof(iv));
        int outl = 0, finl = 0;
        if (EVP_DecryptInit_ex(ctx, EVP_aes_256_cbc(), NULL, key, iv) != 1) { err = "DecryptInit failed"; ok = false; break; }
        EVP_CIPHER_CTX_set_padding(ctx, 0);
        if (EVP_DecryptUpdate(ctx, &dec[0], &outl, &enc[0], (int)n) != 1) { err = "DecryptUpdate failed"; ok = false; break; }
        EVP_DecryptFinal_ex(ctx, &dec[0] + outl, &finl);
        if (fwrite(&dec[0], 1, n, out) != n) { err = "not enough free storage"; ok = false; break; }
        off += n;
    }
    EVP_CIPHER_CTX_free(ctx);
    fclose(in);
    if (fclose(out) != 0 && ok) { err = "not enough free storage"; ok = false; }
    return ok;
}

// Decodes the stream held in in[pos, end) and appends it to out.
static bool xzDecodeOne(FILE *in, long pos, long end, FILE *out, std::string &err)
{
    struct xz_dec *s = xz_dec_init(XZ_DYNALLOC, 64u << 20);
    if (!s) { err = "xz_dec_init failed (out of memory)"; return false; }
    if (fseek(in, pos, SEEK_SET) != 0) { err = "seek failed"; xz_dec_end(s); return false; }

    std::vector<unsigned char> ibuf(CHUNK_SIZE), obuf(CHUNK_SIZE);
    struct xz_buf b;
    b.in = &ibuf[0]; b.in_pos = 0; b.in_size = 0;
    b.out = &obuf[0]; b.out_pos = 0; b.out_size = obuf.size();

    long left = end - pos;
    bool ok = false;
    for (;;) {
        if (b.in_pos == b.in_size && left > 0) {
            size_t want = left < (long)ibuf.size() ? (size_t)left : ibuf.size();
            size_t got = fread(&ibuf[0], 1, want, in);
            left = got ? left - (long)got : 0;
            b.in_pos = 0; b.in_size = got;
        }
        size_t inBefore = b.in_pos;
        enum xz_ret r = xz_dec_run(s, &b);
        size_t produced = b.out_pos;
        if (produced > 0) {
            if (fwrite(&obuf[0], 1, produced, out) != produced) { err = "not enough free storage"; break; }
            b.out_pos = 0;
        }
        if (r == XZ_STREAM_END) { ok = true; break; }
        if (r == XZ_OK || r == XZ_UNSUPPORTED_CHECK) {
            if (b.in_pos == inBefore && produced == 0 && left == 0) { err = "XZ stream is truncated"; break; }
            continue;
        }
        char tmp[48];
        sprintf(tmp, "xz error %d", (int)r);
        err = tmp;
        break;
    }
    xz_dec_end(s);
    return ok;
}

bool xzDecodeFile(const std::string &plainPath, const std::string &outPath, size_t &xzOffset, std::string &err)
{
    static bool inited = false;
    if (!inited) { xz_crc32_init(); xz_crc64_init(); inited = true; }

    FILE *in = fopen(plainPath.c_str(), "rb");
    if (!in) { err = "cannot open the decrypted file"; return false; }
    long total = fileSizeOf(in);

    std::vector<long> starts;
    long p = findInFile(in, XZ_MAGIC, sizeof(XZ_MAGIC), 0);
    while (p >= 0) { starts.push_back(p); p = findInFile(in, XZ_MAGIC, sizeof(XZ_MAGIC), p + 1); }
    if (starts.empty()) { err = "no XZ data in the ZDB4.0 file"; fclose(in); return false; }

    FILE *out = fopen(outPath.c_str(), "wb");
    if (!out) { err = "cannot write temporary file"; fclose(in); return false; }
    xzOffset = (size_t)starts[0];
    bool any = false, full = false;
    std::string lastErr;
    for (size_t i = 0; i < starts.size() && !full; ++i) {
        long end = (i + 1 < starts.size()) ? starts[i + 1] : total;
        long before = ftell(out);
        std::string e1;
        if (xzDecodeOne(in, starts[i], end, out, e1)) {
            any = true;
        } else {
            // A failed stream is cut back out of the output.
            fflush(out);
            if (ftruncate(fileno(out), before) != 0 || fseek(out, before, SEEK_SET) != 0) full = true;
            if (e1 == "not enough free storage") full = true;
            lastErr = e1;
        }
    }
    fclose(in);
    if (fclose(out) != 0) full = true;
    if (full) { err = "not enough free storage"; return false; }
    if (!any) { err = "could not unpack any XZ stream: " + lastErr; return false; }
    return true;
}

static unsigned be16(const unsigned char *s) { return (s[0] << 8) | s[1]; }
static unsigned be32(const unsigned char *s)
{
    return ((unsigned)s[0] << 24) | ((unsigned)s[1] << 16) | ((unsigned)s[2] << 8) | (unsigned)s[3];
}

static bool sqliteAt(FILE *f, long pos)
{
    char m[sizeof(SQLITE_MAGIC)];
    return fseek(f, pos, SEEK_SET) == 0 && fread(m, 1, sizeof(m), f) == sizeof(m)
        && memcmp(m, SQLITE_MAGIC, sizeof(m)) == 0;
}

std::vector<Span> splitSqliteFile(const std::string &path)
{
    std::vector<Span> parts;
    FILE *f = fopen(path.c_str(), "rb");
    if (!f) return parts;
    const unsigned char *magic = (const unsigned char *)SQLITE_MAGIC;
    long total = fileSizeOf(f);
    long pos = findInFile(f, magic, sizeof(SQLITE_MAGIC), 0);
    while (pos >= 0 && pos < total) {
        size_t size = 0;
        unsigned char head[100];
        if (fseek(f, pos, SEEK_SET) == 0 && fread(head, 1, sizeof(head), f) == sizeof(head)) {
            unsigned ps = be16(head + 16);
            if (ps == 1) ps = 65536;
            unsigned pc = be32(head + 28);
            bool okPs = (ps >= 512 && ps <= 65536 && (ps & (ps - 1)) == 0);
            if (okPs && pc > 0 && (unsigned long long)ps * pc <= (unsigned long long)(total - pos))
                size = (size_t)ps * pc;
        }
        long next = size ? pos + (long)size : 0;
        if (!size || (next != total && !sqliteAt(f, next))) {
            // Header is untrusted: cut at the next SQLite magic or end of file.
            long n = findInFile(f, magic, sizeof(SQLITE_MAGIC), pos + 1);
            next = n < 0 ? total : n;
            size = (size_t)(next - pos);
        }
        Span sp; sp.offset = (size_t)pos; sp.size = size;
        parts.push_back(sp);
        pos = next < total ? findInFile(f, magic, sizeof(SQLITE_MAGIC), next) : -1;
    }
    fclose(f);
    return parts;
}

bool copySpan(const std::string &inPath, const Span &span, const std::string &outPath)
{
    FILE *in = fopen(inPath.c_str(), "rb");
    if (!in) return false;
    FILE *out = fopen(outPath.c_str(), "wb");
    if (!out) { fclose(in); return false; }
    std::vector<char> buf(CHUNK_SIZE);
    size_t left = span.size;
    bool ok = (fseek(in, (long)span.offset, SEEK_SET) == 0);
    while (ok && left > 0) {
        size_t n = left < buf.size() ? left : buf.size();
        ok = fread(&buf[0], 1, n, in) == n && fwrite(&buf[0], 1, n, out) == n;
        left -= n;
    }
    fclose(in);
    if (fclose(out) != 0) ok = false;
    return ok;
}

std::vector<std::string> parseTocNames(const std::string &plain, size_t xzStart)
{
    std::vector<std::string> names;
    size_t end = xzStart < plain.size() ? xzStart : plain.size();
    size_t i = 0;
    while (i + 3 <= end) {
        if (plain[i] == '.' && plain[i + 1] == 'd' && plain[i + 2] == 'b') {
            size_t j = i;
            while (j > 0 && plain[j - 1] >= '0' && plain[j - 1] <= '9') --j;
            if (j < i) {
                size_t k = j;
                if (k >= 6 && plain.compare(k - 6, 6, "group_") == 0) k -= 6;
                names.push_back(plain.substr(k, i + 3 - k));
            }
            i += 3;
        } else {
            ++i;
        }
    }
    return names;
}

void *rsaGenerate(int bits)
{
    RSA *rsa = RSA_new();
    BIGNUM *e = BN_new();
    if (!rsa || !e) { if (rsa) RSA_free(rsa); if (e) BN_free(e); return NULL; }
    BN_set_word(e, 65537);
    int ok = RSA_generate_key_ex(rsa, bits, e, NULL);
    BN_free(e);
    if (ok != 1) { RSA_free(rsa); return NULL; }
    return rsa;
}

bool rsaPublicKeyDer(void *r, std::string &der)
{
    RSA *rsa = (RSA *)r;
    if (!rsa) return false;
    int len = i2d_RSA_PUBKEY(rsa, NULL);
    if (len <= 0) return false;
    der.assign((size_t)len, '\0');
    unsigned char *p = (unsigned char *)&der[0];
    return i2d_RSA_PUBKEY(rsa, &p) == len;
}

bool rsaPrivateDecrypt(void *r, const std::string &cipher, std::string &plain)
{
    RSA *rsa = (RSA *)r;
    if (!rsa || cipher.empty()) return false;
    std::string out((size_t)RSA_size(rsa), '\0');
    int n = RSA_private_decrypt((int)cipher.size(), (const unsigned char *)cipher.data(),
                                (unsigned char *)&out[0], rsa, RSA_PKCS1_PADDING);
    if (n < 0) return false;
    plain.assign(out, 0, (size_t)n);
    return true;
}

void rsaFree(void *r)
{
    if (r) RSA_free((RSA *)r);
}

static bool inflateAuto(const std::string &in, std::string &out)
{
    z_stream zs;
    memset(&zs, 0, sizeof(zs));
    if (inflateInit2(&zs, 15 + 32) != Z_OK) return false;
    zs.next_in  = (Bytef *)in.data();
    zs.avail_in = (uInt)in.size();
    out.clear();
    char buf[16384];
    int ret = Z_OK;
    while (ret == Z_OK) {
        zs.next_out  = (Bytef *)buf;
        zs.avail_out = sizeof(buf);
        ret = inflate(&zs, Z_NO_FLUSH);
        if (ret != Z_OK && ret != Z_STREAM_END) break;
        out.append(buf, sizeof(buf) - zs.avail_out);
    }
    inflateEnd(&zs);
    return ret == Z_STREAM_END;
}

bool inflateFile(const std::string &inPath, const std::string &outPath)
{
    FILE *in = fopen(inPath.c_str(), "rb");
    if (!in) return false;
    FILE *out = fopen(outPath.c_str(), "wb");
    if (!out) { fclose(in); return false; }
    z_stream zs;
    memset(&zs, 0, sizeof(zs));
    int ret = inflateInit2(&zs, 15 + 32);
    std::vector<unsigned char> ibuf(CHUNK_SIZE), obuf(CHUNK_SIZE);
    while (ret == Z_OK) {
        if (zs.avail_in == 0) {
            zs.avail_in = (uInt)fread(&ibuf[0], 1, ibuf.size(), in);
            zs.next_in  = &ibuf[0];
            if (zs.avail_in == 0) break;
        }
        zs.next_out  = &obuf[0];
        zs.avail_out = (uInt)obuf.size();
        ret = inflate(&zs, Z_NO_FLUSH);
        if (ret != Z_OK && ret != Z_STREAM_END) break;
        size_t produced = obuf.size() - zs.avail_out;
        if (fwrite(&obuf[0], 1, produced, out) != produced) { ret = Z_ERRNO; break; }
    }
    inflateEnd(&zs);
    fclose(in);
    bool closed = (fclose(out) == 0);
    return closed && ret == Z_STREAM_END;
}

static bool waitFd(int fd, bool forWrite, int ms)
{
    fd_set set;
    FD_ZERO(&set);
    FD_SET(fd, &set);
    struct timeval tv;
    tv.tv_sec = ms / 1000;
    tv.tv_usec = (ms % 1000) * 1000;
    int r = select(fd + 1, forWrite ? NULL : &set, forWrite ? &set : NULL, NULL, &tv);
    return r > 0;
}

static std::string lowerStr(std::string s)
{
    for (size_t i = 0; i < s.size(); ++i) if (s[i] >= 'A' && s[i] <= 'Z') s[i] = (char)(s[i] - 'A' + 'a');
    return s;
}

static std::string lastSslError()
{
    char buf[200];
    unsigned long e = ERR_get_error();
    if (!e) return std::string("(no OpenSSL error)");
    ERR_error_string_n(e, buf, sizeof(buf));
    return std::string(buf);
}

bool httpsGet(const std::string &host, int port, const std::string &path, const std::string &extraHeaders,
              int timeoutSec, std::string &body, int &status, std::string &info)
{
    body.clear();
    status = 0;
    info.clear();

    static bool inited = false;
    if (!inited) { SSL_library_init(); SSL_load_error_strings(); OpenSSL_add_all_algorithms(); inited = true; }

    struct addrinfo hints, *res = 0;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    char portStr[16];
    sprintf(portStr, "%d", port);
    if (getaddrinfo(host.c_str(), portStr, &hints, &res) != 0 || !res) { info = "DNS failed"; return false; }
    int fd = -1;
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd < 0) continue;
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
        int c = connect(fd, ai->ai_addr, ai->ai_addrlen);
        if (c == 0 || (errno == EINPROGRESS && waitFd(fd, true, timeoutSec * 1000))) {
            int soerr = 0;
            socklen_t sl = sizeof(soerr);
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &soerr, &sl);
            if (soerr == 0) break;
        }
        close(fd);
        fd = -1;
    }
    freeaddrinfo(res);
    if (fd < 0) { info = "connect failed"; return false; }
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) & ~O_NONBLOCK);
    struct timeval tv;
    tv.tv_sec = timeoutSec; tv.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    SSL_CTX *ctx = SSL_CTX_new(TLS_client_method());
    if (!ctx) { info = "SSL_CTX_new failed: " + lastSslError(); close(fd); return false; }
    SSL_CTX_set_min_proto_version(ctx, TLS1_2_VERSION);
    SSL_CTX_set_verify(ctx, SSL_VERIFY_NONE, NULL);
    SSL *ssl = SSL_new(ctx);
    if (!ssl) { info = "SSL_new failed"; SSL_CTX_free(ctx); close(fd); return false; }
    SSL_set_fd(ssl, fd);
    SSL_set_tlsext_host_name(ssl, host.c_str());
    if (SSL_connect(ssl) != 1) {
        info = "TLS handshake failed: " + lastSslError();
        SSL_free(ssl); SSL_CTX_free(ctx); close(fd);
        return false;
    }
    info = std::string(SSL_get_version(ssl)) + " " + SSL_get_cipher(ssl);

    std::string req = "GET " + path + " HTTP/1.1\r\nHost: " + host + "\r\n" + extraHeaders +
                      "Accept-Encoding: gzip, deflate\r\nConnection: close\r\n\r\n";
    size_t sent = 0;
    while (sent < req.size()) {
        int n = SSL_write(ssl, req.data() + sent, (int)(req.size() - sent));
        if (n <= 0) { info += " | SSL_write failed: " + lastSslError(); SSL_free(ssl); SSL_CTX_free(ctx); close(fd); return false; }
        sent += (size_t)n;
    }

    std::string resp;
    char buf[16384];
    for (;;) {
        int n = SSL_read(ssl, buf, sizeof(buf));
        if (n > 0) {
            resp.append(buf, (size_t)n);
            if (resp.size() > (size_t)(96u << 20)) break;
            continue;
        }
        break;
    }
    SSL_shutdown(ssl);
    SSL_free(ssl);
    SSL_CTX_free(ctx);
    close(fd);

    size_t he = resp.find("\r\n\r\n");
    if (he == std::string::npos || resp.compare(0, 5, "HTTP/") != 0) { info += " | no valid HTTP response"; return false; }
    size_t sp = resp.find(' ');
    status = (sp == std::string::npos) ? 0 : atoi(resp.c_str() + sp + 1);
    std::string head = lowerStr(resp.substr(0, he));
    std::string raw = resp.substr(he + 4);

    bool chunked = head.find("transfer-encoding: chunked") != std::string::npos;
    bool gz = head.find("content-encoding: gzip") != std::string::npos || head.find("content-encoding: deflate") != std::string::npos;
    if (chunked) {
        std::string out;
        size_t pos = 0;
        while (pos < raw.size()) {
            size_t le = raw.find("\r\n", pos);
            if (le == std::string::npos) break;
            unsigned long sz = strtoul(raw.substr(pos, le - pos).c_str(), NULL, 16);
            pos = le + 2;
            if (sz == 0) break;
            if (pos + sz > raw.size()) { out.append(raw, pos, std::string::npos); break; }
            out.append(raw, pos, sz);
            pos += sz + 2;
        }
        raw.swap(out);
    }
    if (gz) {
        std::string plain;
        if (inflateAuto(raw, plain)) raw.swap(plain); else info += " | gzip decode failed";
    }
    body.swap(raw);
    return true;
}

namespace {

struct TlsConn {
    int fd; SSL_CTX *ctx; SSL *ssl;
    TlsConn() : fd(-1), ctx(0), ssl(0) {}
    ~TlsConn()
    {
        if (ssl) { SSL_shutdown(ssl); SSL_free(ssl); }
        if (ctx) SSL_CTX_free(ctx);
        if (fd >= 0) close(fd);
    }
    bool open(const std::string &host, int port, int timeoutSec, std::string &info);
};

bool TlsConn::open(const std::string &host, int port, int timeoutSec, std::string &info)
{
    static bool inited = false;
    if (!inited) { SSL_library_init(); SSL_load_error_strings(); OpenSSL_add_all_algorithms(); inited = true; }

    struct addrinfo hints, *res = 0;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    char portStr[16];
    sprintf(portStr, "%d", port);
    if (getaddrinfo(host.c_str(), portStr, &hints, &res) != 0 || !res) { info = "DNS failed"; return false; }
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd < 0) continue;
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
        int c = connect(fd, ai->ai_addr, ai->ai_addrlen);
        if (c == 0 || (errno == EINPROGRESS && waitFd(fd, true, timeoutSec * 1000))) {
            int soerr = 0;
            socklen_t sl = sizeof(soerr);
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &soerr, &sl);
            if (soerr == 0) break;
        }
        close(fd);
        fd = -1;
    }
    freeaddrinfo(res);
    if (fd < 0) { info = "connect failed"; return false; }
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) & ~O_NONBLOCK);
    struct timeval tv;
    tv.tv_sec = timeoutSec; tv.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    ctx = SSL_CTX_new(TLS_client_method());
    if (!ctx) { info = "SSL_CTX_new failed: " + lastSslError(); return false; }
    SSL_CTX_set_min_proto_version(ctx, TLS1_2_VERSION);
    SSL_CTX_set_verify(ctx, SSL_VERIFY_NONE, NULL);
    ssl = SSL_new(ctx);
    if (!ssl) { info = "SSL_new failed"; return false; }
    SSL_set_fd(ssl, fd);
    SSL_set_tlsext_host_name(ssl, host.c_str());
    if (SSL_connect(ssl) != 1) { info = "TLS handshake failed: " + lastSslError(); return false; }
    info = std::string(SSL_get_version(ssl)) + " " + SSL_get_cipher(ssl);
    return true;
}

// Writes an HTTP body to a file, undoing chunked transfer encoding on the fly.
struct BodySink {
    FILE *f; bool chunked, done, failed; long bytes; size_t left; std::string line; int skip;
    BodySink() : f(0), chunked(false), done(false), failed(false), bytes(0), left(0), skip(0) {}
    void write(const char *p, size_t n)
    {
        if (n && fwrite(p, 1, n, f) != n) failed = true;
        bytes += (long)n;
    }
    void feed(const char *p, size_t n)
    {
        if (!chunked) { write(p, n); return; }
        while (n > 0 && !done && !failed) {
            if (skip > 0) { --skip; ++p; --n; continue; }          // CRLF after a chunk
            if (left > 0) {
                size_t k = n < left ? n : left;
                write(p, k); p += k; n -= k; left -= k;
                if (left == 0) skip = 2;
                continue;
            }
            char c = *p++; --n;                                     // chunk size line
            if (c != '\n') { line += c; continue; }
            left = (size_t)strtoul(line.c_str(), NULL, 16);
            line.clear();
            if (left == 0) done = true;
        }
    }
};

}

bool httpsGetToFile(const std::string &host, int port, const std::string &path, const std::string &extraHeaders,
                    int timeoutSec, const std::string &outPath, long &bytes, int &status, std::string &info)
{
    bytes = 0;
    status = 0;
    info.clear();
    TlsConn conn;
    if (!conn.open(host, port, timeoutSec, info)) return false;

    std::string req = "GET " + path + " HTTP/1.1\r\nHost: " + host + "\r\n" + extraHeaders +
                      "Accept-Encoding: identity\r\nConnection: close\r\n\r\n";
    size_t sent = 0;
    while (sent < req.size()) {
        int n = SSL_write(conn.ssl, req.data() + sent, (int)(req.size() - sent));
        if (n <= 0) { info += " | SSL_write failed: " + lastSslError(); return false; }
        sent += (size_t)n;
    }

    std::string head;
    char buf[16384];
    BodySink sink;
    bool gz = false, inBody = false;
    while (!sink.done && !sink.failed) {
        int n = SSL_read(conn.ssl, buf, sizeof(buf));
        if (n <= 0) break;
        if (inBody) { sink.feed(buf, (size_t)n); continue; }
        head.append(buf, (size_t)n);
        size_t he = head.find("\r\n\r\n");
        if (he == std::string::npos) {
            if (head.size() > 65536) break;
            continue;
        }
        if (head.compare(0, 5, "HTTP/") != 0) break;
        size_t sp = head.find(' ');
        status = (sp == std::string::npos) ? 0 : atoi(head.c_str() + sp + 1);
        std::string low = lowerStr(head.substr(0, he));
        sink.chunked = low.find("transfer-encoding: chunked") != std::string::npos;
        gz = low.find("content-encoding: gzip") != std::string::npos || low.find("content-encoding: deflate") != std::string::npos;
        sink.f = fopen(outPath.c_str(), "wb");
        if (!sink.f) { info += " | cannot write temporary file"; return false; }
        inBody = true;
        sink.feed(head.data() + he + 4, head.size() - he - 4);
    }
    if (!inBody) { info += " | no valid HTTP response"; return false; }
    if (fclose(sink.f) != 0) sink.failed = true;
    if (sink.failed) { info += " | not enough free storage"; return false; }
    bytes = sink.bytes;
    if (gz) {
        std::string tmp = outPath + ".inflated";
        if (inflateFile(outPath, tmp) && rename(tmp.c_str(), outPath.c_str()) == 0) {
            FILE *f = fopen(outPath.c_str(), "rb");
            if (f) { bytes = fileSizeOf(f); fclose(f); }
        } else {
            info += " | gzip decode failed";
        }
    }
    return true;
}

bool httpsRequest(const std::string &method, const std::string &host, int port, const std::string &path,
                  const std::string &extraHeaders, const std::string &reqBody, int timeoutSec,
                  std::string &body, int &status, std::string &respHead, std::string &info)
{
    body.clear();
    status = 0;
    respHead.clear();
    info.clear();

    static bool inited = false;
    if (!inited) { SSL_library_init(); SSL_load_error_strings(); OpenSSL_add_all_algorithms(); inited = true; }

    struct addrinfo hints, *res = 0;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    char portStr[16];
    sprintf(portStr, "%d", port);
    if (getaddrinfo(host.c_str(), portStr, &hints, &res) != 0 || !res) { info = "DNS failed"; return false; }
    int fd = -1;
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd < 0) continue;
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
        int c = connect(fd, ai->ai_addr, ai->ai_addrlen);
        if (c == 0 || (errno == EINPROGRESS && waitFd(fd, true, timeoutSec * 1000))) {
            int soerr = 0;
            socklen_t sl = sizeof(soerr);
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &soerr, &sl);
            if (soerr == 0) break;
        }
        close(fd);
        fd = -1;
    }
    freeaddrinfo(res);
    if (fd < 0) { info = "connect failed"; return false; }
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) & ~O_NONBLOCK);
    struct timeval tv;
    tv.tv_sec = timeoutSec; tv.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    SSL_CTX *ctx = SSL_CTX_new(TLS_client_method());
    if (!ctx) { info = "SSL_CTX_new failed: " + lastSslError(); close(fd); return false; }
    SSL_CTX_set_min_proto_version(ctx, TLS1_2_VERSION);
    SSL_CTX_set_verify(ctx, SSL_VERIFY_NONE, NULL);
    SSL *ssl = SSL_new(ctx);
    if (!ssl) { info = "SSL_new failed"; SSL_CTX_free(ctx); close(fd); return false; }
    SSL_set_fd(ssl, fd);
    SSL_set_tlsext_host_name(ssl, host.c_str());
    if (SSL_connect(ssl) != 1) {
        info = "TLS handshake failed: " + lastSslError();
        SSL_free(ssl); SSL_CTX_free(ctx); close(fd);
        return false;
    }
    info = std::string(SSL_get_version(ssl)) + " " + SSL_get_cipher(ssl);

    std::string req = method + " " + path + " HTTP/1.1\r\nHost: " + host + "\r\n" + extraHeaders;
    if (method != "GET") {
        char cl[48];
        sprintf(cl, "Content-Length: %lu\r\n", (unsigned long)reqBody.size());
        req += cl;
    }
    req += "Accept-Encoding: gzip, deflate\r\nConnection: close\r\n\r\n";
    req += reqBody;
    size_t sent = 0;
    while (sent < req.size()) {
        int n = SSL_write(ssl, req.data() + sent, (int)(req.size() - sent));
        if (n <= 0) { info += " | SSL_write failed: " + lastSslError(); SSL_free(ssl); SSL_CTX_free(ctx); close(fd); return false; }
        sent += (size_t)n;
    }

    std::string resp;
    char buf[16384];
    for (;;) {
        int n = SSL_read(ssl, buf, sizeof(buf));
        if (n > 0) {
            resp.append(buf, (size_t)n);
            if (resp.size() > (size_t)(96u << 20)) break;
            continue;
        }
        break;
    }
    SSL_shutdown(ssl);
    SSL_free(ssl);
    SSL_CTX_free(ctx);
    close(fd);

    size_t he = resp.find("\r\n\r\n");
    if (he == std::string::npos || resp.compare(0, 5, "HTTP/") != 0) { info += " | no valid HTTP response"; return false; }
    size_t sp = resp.find(' ');
    status = (sp == std::string::npos) ? 0 : atoi(resp.c_str() + sp + 1);
    respHead = resp.substr(0, he);
    std::string head = lowerStr(respHead);
    std::string raw = resp.substr(he + 4);

    bool chunked = head.find("transfer-encoding: chunked") != std::string::npos;
    bool gz = head.find("content-encoding: gzip") != std::string::npos || head.find("content-encoding: deflate") != std::string::npos;
    if (chunked) {
        std::string out;
        size_t pos = 0;
        while (pos < raw.size()) {
            size_t le = raw.find("\r\n", pos);
            if (le == std::string::npos) break;
            unsigned long sz = strtoul(raw.substr(pos, le - pos).c_str(), NULL, 16);
            pos = le + 2;
            if (sz == 0) break;
            if (pos + sz > raw.size()) { out.append(raw, pos, std::string::npos); break; }
            out.append(raw, pos, sz);
            pos += sz + 2;
        }
        raw.swap(out);
    }
    if (gz) {
        std::string plain;
        if (inflateAuto(raw, plain)) raw.swap(plain); else info += " | gzip decode failed";
    }
    body.swap(raw);
    return true;
}

}
