#ifndef PHONESYNCCORE_HPP
#define PHONESYNCCORE_HPP
#include <string>
#include <vector>
#include <stddef.h>

namespace PhoneSyncCore {

struct Span { size_t offset; size_t size; };

bool deriveAesKey(const std::string &keyHex, unsigned char key[32]);

// The backup can be far larger than the app may hold in memory, so every step below works file to file
// in small blocks.
bool decryptDbCryptFile(const std::string &inPath, const std::string &outPath, const std::string &aesKeyHex,
                        bool &footerFound, std::string &err);

// Decodes every XZ stream found in plainPath into outPath. xzOffset is where the first stream starts.
bool xzDecodeFile(const std::string &plainPath, const std::string &outPath, size_t &xzOffset, std::string &err);

// Positions of the SQLite databases concatenated in path.
std::vector<Span> splitSqliteFile(const std::string &path);

bool copySpan(const std::string &inPath, const Span &span, const std::string &outPath);

// gzip/zlib file -> file.
bool inflateFile(const std::string &inPath, const std::string &outPath);

std::vector<std::string> parseTocNames(const std::string &head, size_t xzStart);

// rsa is an opaque RSA*; free it with rsaFree().
void *rsaGenerate(int bits);
bool  rsaPublicKeyDer(void *rsa, std::string &der);
bool  rsaPrivateDecrypt(void *rsa, const std::string &cipher, std::string &plain);
void  rsaFree(void *rsa);

std::string toHex(const std::string &bytes);

// Plain-OpenSSL HTTPS GET forced to TLS 1.2 (QSslSocket is too limited on BB10).
// extraHeaders lines must each end with \r\n.
bool httpsGet(const std::string &host, int port, const std::string &path, const std::string &extraHeaders,
              int timeoutSec, std::string &body, int &status, std::string &info);

// Same GET, but the body is written to outPath as it arrives.
bool httpsGetToFile(const std::string &host, int port, const std::string &path, const std::string &extraHeaders,
                    int timeoutSec, const std::string &outPath, long &bytes, int &status, std::string &info);

// Same, for any method. respHead is the raw status line + headers; reqBody is sent for non-GET.
bool httpsRequest(const std::string &method, const std::string &host, int port, const std::string &path,
                  const std::string &extraHeaders, const std::string &reqBody, int timeoutSec,
                  std::string &body, int &status, std::string &respHead, std::string &info);

}

#endif
