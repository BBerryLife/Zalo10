# Headless service that receives notifications while the UI app is closed. Lives in
# src/headless/ inside the Zalo10 repo and shares its sources from the parent src/.
APP_NAME = Zalo10Headless

CONFIG += qt warn_on
CONFIG -= cascades10
# QtGui only for QImage in ZaloService (no QApplication/widgets).
QT += network script gui

UI_SRC = ..

# ZaloService is split across core/<area>/ in Zalo10 (auth, contacts, db, messages, network,
# phonesync, websocket). Those folders are globbed so new files added there are picked up
# automatically. ZaloService_ContactPicker.cpp (Cascades) is deliberately NOT included: the
# headless build uses src/core/ContactPickerStub.cpp instead.

LIBS += -lbbsystem -lbb -lbbplatform -lbbdevice -lbbpim -lunifieddatasourcec
# -lbps: CallAlertDialog uses the libbps dialog API directly.
LIBS += -lbps
# -lbbmultimedia: RingtonePlayer (MediaPlayer) rings while the app is closed.
LIBS += -lbbmultimedia
LIBS += -lQtNetwork -lQtScript -lQtGui
LIBS += -lsqlite3
# Bundled OpenSSL 1.1.1w (static), shared with Zalo10: the system headers/libs are 1.0.x and lack
# TLS_client_method/SSL_CTX_set_min_proto_version used by the shared Zalo10 sources.
simulator {
    INCLUDEPATH += $$PWD/$$UI_SRC/third_party/prebuilt/simulator/openssl/include
    LIBS += $$PWD/$$UI_SRC/third_party/prebuilt/simulator/openssl/lib/libssl.a
    LIBS += $$PWD/$$UI_SRC/third_party/prebuilt/simulator/openssl/lib/libcrypto.a
    QMAKE_LFLAGS += -Wl,--exclude-libs,ALL
}
device {
    INCLUDEPATH += $$PWD/$$UI_SRC/third_party/prebuilt/device/openssl/include
    LIBS += $$PWD/$$UI_SRC/third_party/prebuilt/device/openssl/lib/libssl.a
    LIBS += $$PWD/$$UI_SRC/third_party/prebuilt/device/openssl/lib/libcrypto.a
    QMAKE_LFLAGS += -Wl,--exclude-libs,ALL
}
LIBS += -lsocket   # POSIX sockets used directly by PhoneSyncCore::httpsGet
# zlib must be explicit: ZaloService_WebSocket.cpp uses inflate*/deflate*, and the service
# doesn't link Cascades (which provides libz for the UI).
LIBS += -lz
LIBS += -L$$PWD/$$UI_SRC/third_party/webp/lib -lwebpdecoder

INCLUDEPATH += src $$UI_SRC $$UI_SRC/third_party/webp/include

# src/third_party/xz is vendored in Zalo10; built in qcc's default C mode, no -std=gnu99.
INCLUDEPATH += $$(QNX_TARGET)/usr/include/qt4/QtGui

HEADERS += \
    src/core/ServiceController.hpp \
    $$UI_SRC/core/ServiceHandoff.hpp \
    $$UI_SRC/utils/LogSanitizer.hpp \
    $$UI_SRC/utils/ZaloNetworkManager.hpp \
    $$UI_SRC/core/PhoneSyncCore.hpp \
    $$UI_SRC/utils/ZaloCookieJar.hpp \
    $$UI_SRC/core/ZaloService.hpp \
    $$UI_SRC/utils/ZaloServiceUtils.hpp \
    $$UI_SRC/core/HubIntegration.hpp \
    $$UI_SRC/core/voice/LockCallOverlay.hpp \
    $$UI_SRC/core/voice/CallAlertDialog.hpp \
    $$UI_SRC/core/voice/RingtonePlayer.hpp \
    $$UI_SRC/core/voice/CallEngineHost.hpp \
    $$UI_SRC/core/voice/VoiceDeviceProfile.hpp

SOURCES += \
    src/main.cpp \
    src/core/ServiceController.cpp \
    src/core/ContactPickerStub.cpp \
    $$UI_SRC/core/ZaloService.cpp \
    $$UI_SRC/core/ZaloService_Crypto.cpp \
    $$UI_SRC/core/ZaloService_Sync.cpp \
    $$files($$UI_SRC/core/auth/*.cpp) \
    $$files($$UI_SRC/core/contacts/*.cpp) \
    $$files($$UI_SRC/core/db/*.cpp) \
    $$files($$UI_SRC/core/messages/*.cpp) \
    $$files($$UI_SRC/core/network/*.cpp) \
    $$files($$UI_SRC/core/phonesync/*.cpp) \
    $$files($$UI_SRC/core/websocket/*.cpp) \
    $$UI_SRC/core/PhoneSyncCore.cpp \
    $$UI_SRC/third_party/xz/xz_crc32.c \
    $$UI_SRC/third_party/xz/xz_crc64.c \
    $$UI_SRC/third_party/xz/xz_dec_stream.c \
    $$UI_SRC/third_party/xz/xz_dec_lzma2.c \
    $$UI_SRC/core/HubIntegration.cpp \
    $$UI_SRC/core/HubIntegration_Init.cpp \
    $$UI_SRC/core/voice/CallAlertDialog.cpp \
    $$UI_SRC/core/voice/RingtonePlayer.cpp \
    $$UI_SRC/core/voice/LockCallOverlay.cpp \
    $$UI_SRC/core/voice/CallEngineHost.cpp \
    $$UI_SRC/core/voice/CallEngineHost_Engine.cpp \
    $$UI_SRC/core/voice/CallEngineHost_Probe.cpp
