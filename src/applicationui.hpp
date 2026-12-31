#ifndef ApplicationUI_HPP_
#define ApplicationUI_HPP_

#include <QObject>
#include <QString>
#include <QSettings>
#include <QNetworkAccessManager>
#include <bb/system/InvokeManager>
#include <bb/system/CardDoneMessage>
#include <bb/cascades/ThemeSupport>

namespace bb { namespace cascades { class LocaleHandler; class AbstractPane; } }
class QTranslator;
class QNetworkReply;
class QSslError;
class ZaloService;
class VoiceCallBridge;

#include <QtLocationSubset/QGeoPositionInfo>
#include <QtLocationSubset/QGeoPositionInfoSource>

// Unqualified names, so moc's signature of the slot matches the signal's.
using QtMobilitySubset::QGeoPositionInfo;
using QtMobilitySubset::QGeoPositionInfoSource;

class ApplicationUI : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool squareScreen READ squareScreen CONSTANT)
    Q_PROPERTY(int screenWidthPx READ screenWidthPx CONSTANT)
    Q_PROPERTY(int screenHeightPx READ screenHeightPx CONSTANT)

public:
    // Square displays (Q5/Q10/Q20/Passport) vs portrait (Z3/Z10/Z20/Z30). Physical pixels.
    bool squareScreen() const;
    int  screenWidthPx() const;   // the shorter side, i.e. the width in portrait
    int  screenHeightPx() const;  // the longer side
    explicit ApplicationUI();
    virtual ~ApplicationUI() {}

    void pingHandoffService(const char *action);

public slots:
    void onServicePingFinished();
    void onBringToFront(int shape);
    void onBringReplyFinished();
    void invokeEmail(const QString &to, const QString &subject);
    void minimizeApp();
    Q_INVOKABLE void setDarkTheme(bool dark);
    Q_INVOKABLE bool getDarkTheme();
    // Contacts / Groups tabs: tiles per row of the grid view (4 = default, 3, or 2 wide rectangular tiles).
    Q_INVOKABLE void setGridColumns(int columns);
    Q_INVOKABLE int  getGridColumns();
    // Grid or list view of a tab ("contacts", "groups"); "grid" unless the person switched it.
    Q_INVOKABLE void setViewMode(const QString &tab, const QString &mode);
    Q_INVOKABLE QString getViewMode(const QString &tab);
    Q_INVOKABLE void setShowRecalledMessages(bool show);
    Q_INVOKABLE bool getShowRecalledMessages();
    // Emoji panel: also show the Android 4.3 emoji (off = BBM emoticons only).
    Q_INVOKABLE void setMoreEmoji(bool more);
    Q_INVOKABLE bool getMoreEmoji();
    // Chat bubble style: "merged" (default: consecutive messages share one bubble) or "separate" (one bubble each).
    Q_INVOKABLE void setBubbleStyle(const QString &style);
    Q_INVOKABLE QString getBubbleStyle();
    Q_INVOKABLE void setNotifySound(const QString &name);   // "" = BBM present
    Q_INVOKABLE QString getNotifySound();
    // Compact chat: no message bubbles at all (text, pictures, files, links), tighter spacing.
    Q_INVOKABLE void setCompactMode(bool compact);
    Q_INVOKABLE bool getCompactMode();
    // UI language: "system" (follow the device), "en", "vi", "zh", "ko" or "ja". Applied at once.
    Q_INVOKABLE QString getLanguage();
    Q_INVOKABLE void setLanguage(const QString &lang);
    // Boolean UI settings (showPinboard, slimChat, swapBubbles, activeFrameMessages, feedsEnabled, guideShown).
    // Files another app shared with Zalo10 (bb.action.SHARE): sent to a chosen contact or group.
    Q_INVOKABLE void sendSharedMedia(const QVariantList &paths, const QString &threadId, bool isGroup);
    Q_INVOKABLE bool getFlag(const QString &key, bool fallback);
    Q_INVOKABLE void setFlag(const QString &key, bool value);
    // Active frame: newest conversations, the number of unread ones and per-chat unread counts.
    Q_INVOKABLE void updateCover(const QVariantList &items, int unread);
    Q_INVOKABLE void noteUnread(const QString &threadId, bool unread);
    Q_INVOKABLE int unreadCount(const QString &threadId);
    Q_INVOKABLE bool getTosAccepted();
    Q_INVOKABLE void setTosAccepted(bool accepted);
    Q_INVOKABLE void quitApp();
    Q_INVOKABLE QString appVersion();
    Q_INVOKABLE QString exportLog();

    Q_INVOKABLE void checkForUpdate();
    Q_INVOKABLE void fetchChangelog();

    Q_INVOKABLE void copyToClipboard(const QString &text);
    Q_INVOKABLE bool copyImageToClipboard(const QString &localPath);
    Q_INVOKABLE void queryShareTargets(const QString &text);
    Q_INVOKABLE void invokeShareTarget(const QString &target, const QString &action, const QString &text);
    Q_INVOKABLE void queryShareTargetsForImage(const QString &localPath);
    Q_INVOKABLE void invokeShareTargetForImage(const QString &target, const QString &action, const QString &localPath);
    Q_INVOKABLE void openLocalFile(const QString &localPath);
    // Camera card (sys.camera.card): one photo; the file comes back through cameraPhotoCaptured().
    Q_INVOKABLE void captureCameraPhoto();
    // One position fix (access_location_services); answers with locationReady() or locationFailed().
    Q_INVOKABLE void requestLocation();
    // Screen capture (needs <permission>use_camera_desktop</permission>): reads the whole display with libscreen and
    // saves a PNG under /tmp. captureScreenRegion() crops it to a rectangle in screen pixels. The result arrives
    // through screenCaptured() or screenCaptureFailed().
    Q_INVOKABLE void captureScreen();
    Q_INVOKABLE void captureScreenRegion(int x, int y, int w, int h);

    // Hub reply card (InvokeCard startup, see the constructor). closeCard() ends the card; openThreadFromCard() hands
    // the conversation to the main app (a normal bb.action.OPEN invoke) and then closes the card.
    Q_INVOKABLE bool isCardMode() const { return m_cardMode; }
    Q_INVOKABLE void closeCard();
    Q_INVOKABLE void openThreadFromCard(const QString &threadId, bool isGroup);

    Q_INVOKABLE void createTodayEvent(const QString &subject, const QString &body, int durationMinutes);

private slots:
    void onPositionUpdated(const QGeoPositionInfo &info);
    void onPositionTimeout();

signals:
    void openThreadRequested(const QString &threadId, bool isGroup);
    void openFeedsRequested();
    void replyCardRequested(const QString &threadId, bool isGroup);
    void showRecalledMessagesChanged(bool show);
    void bubbleStyleChanged(const QString &style);
    void compactModeChanged(bool compact);
    void flagChanged(const QString &key, bool value);
    void shareRequested(const QVariantList &paths);
    void viewModeChanged(const QString &tab, const QString &mode);
    void moreEmojiChanged(bool more);
    void darkThemeChanged(bool dark);
    void gridColumnsChanged(int columns);
    void updateCheckResult(bool isLatest, const QString &latestVersion, const QString &downloadUrl, const QString &error);
    void changelogReady(const QString &html, const QString &error);
    void shareTargetsReady(const QVariantList &targets);
    void eventCreated(bool success, const QString &error);
    void cameraPhotoCaptured(const QString &path);
    void locationReady(double latitude, double longitude);
    void locationFailed();
    void screenCaptured(const QString &path, int imgWidth, int imgHeight);
    void screenCaptureFailed(const QString &reason);

private slots:
    void onSystemLanguageChanged();
    void onManualExit();
    void onTermSignal(int fd);
    void onInvoked(const bb::system::InvokeRequest &request);
    // Foreground/background tracking: avoids duplicate banner dialogs on top of the Hub sound.
    void onAppFullscreen();
    void onAppNotFullscreen();
    void onUpdateCheckFetchDone();
    void onChangelogFetchDone();
    void onManifestSslErrors(const QList<QSslError> &errors);
    void onQueryTargetsFinished();
    void onChildCardDone(const bb::system::CardDoneMessage &message);
    void onCardAboutToQuit();
    void closeCardLater();

private:
    QString buildChangelogHtml(const QVariantList &versions) const;

    QTranslator*                  m_pTranslator;
    bb::cascades::LocaleHandler*  m_pLocaleHandler;
    bb::system::InvokeManager*    m_pInvokeManager;
    ZaloService*                  m_zService;
    QNetworkAccessManager*        m_updateManager;
    bool                          m_exitHandled;
    QString                       m_pendingShareMimeType;
    bool                          m_waitingCameraPhoto;
    QGeoPositionInfoSource*       m_positionSource;
    bool                          m_waitingPosition;
    bool                          m_cardMode;
    // A Hub tap was handed to the reply card from this (main) process and the card is still open.
    bool                          m_hubTapCard;
    VoiceCallBridge*              m_voice;
    QObject*                      m_cover;
    void applyCoverStyle();
};

#endif
