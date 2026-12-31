#ifndef HUBINTEGRATION_HPP
#define HUBINTEGRATION_HPP

#include <QObject>
#include <QString>
#include <QMap>
#include <QSet>
#include <QUrl>
#include <QTimer>

namespace bb { namespace device { class Led; } }

// Forward-declared as void*: unified_data_source.h is a plain C API and would leak into every
// file that includes this header.

// Wraps the BB10 UDS (Unified Data Source) library: Zalo10 gets its own Hub account, and each thread is one
// inbox item (source_id = threadId) updated in place. The IPC is cheap, so UDS calls run on the main thread.
class HubIntegration : public QObject
{
    Q_OBJECT
public:
    explicit HubIntegration(QObject *parent = 0);
    virtual ~HubIntegration();

    // Opens the UDS connection and registers the account; safe to call repeatedly. Returns false when UDS is
    // unavailable (e.g. Simulator); every other method is then a no-op, so Hub problems never block notifications.
    bool init();

    // Red LED for unread messages, driven by the app itself. In the foreground it stays off.
    void setAppForeground(bool foreground) { m_foreground = foreground; if (foreground) stopLed(); }
    void stopLed();

    // The card process (InvokeCard startup, see ApplicationUI) must never touch the Hub: init() re-creates the
    // account, which would delete every Hub item, the one that was just tapped included.
    void setDisabled(bool disabled) { m_disabled = disabled; }

    void upsertThreadItem(const QString &threadId, bool isGroup,
                           const QString &title, const QString &preview,
                           qint64 timestampMs);

    void markThreadRead(const QString &threadId);

    // Feeds: one item ("Zalo10 Feeds", id FEED_ITEM_ID) in its own category of the Zalo10 account, updated in place;
    // unread grows by addCount. Ids starting with "feed:" are routed to that category by every method below.
    static const char *FEED_ITEM_ID;
    static bool isFeedId(const QString &id);
    void upsertFeedItem(const QString &preview, qint64 timestampMs, int addCount);

    void setAccountLabel(const QString &name);
    void retitleThread(const QString &threadId, const QString &title);
    void removeThreadItem(const QString &threadId);

    // Item state icon, as in the chat list: unread, read-by-them, or the state of our last message
    // (sending / sent / delivered / read / failed). Items are only updated here, never created.
    // noteOutgoing(): our message is now the last of the thread (counts as read).
    // advanceOutgoingState(): delivered (2) / read (3) receipt; ignored when the last message is theirs.
    void noteOutgoing(const QString &threadId, const QString &preview, qint64 timestampMs);
    void advanceOutgoingState(const QString &threadId, int state);

    // Looks up the isGroup saved by the last upsertThreadItem(): the Hub invoke payload only has
    // attributes.sourceId. Returns false (DM) for unknown threads.
    bool isGroupThread(const QString &threadId) const;
    QString titleFor(const QString &threadId) const;   // the title of the thread's Hub item

    // Action names Hub sends to the <invoke-target> (Mark read / Mark unread / Delete); must match
    // <action> in bar-descriptor.xml and the uds_register_item_context_action() calls in init().
    static const char *ACTION_OPEN;
    static const char *ACTION_MARK_READ;
    static const char *ACTION_REPLY;
    static const char *ACTION_MARK_UNREAD;
    static const char *ACTION_DELETE;

    // title/preview/timestamp/isGroup are only used when the thread has no Hub item yet (never notified, or
    // wiped when the account was re-registered): Mark as Unread then creates one.
    void markThreadUnread(const QString &threadId, const QString &title = QString(),
                          const QString &preview = QString(), qint64 timestampMs = 0, bool isGroup = false);
    static bool isItemAction(const QString &action);

    // Marks read every Hub item that the app itself no longer shows as unread (a chat read in the app, a thread
    // that was removed, Feeds already seen), so the app icon spark cannot outlive the unread state in the app.
    // Chats still unread in the app keep their item, and with it the spark.
    void reconcileUnread(const QStringList &unreadThreadIds, bool feedsUnseen);

    // Absolute path of the app's installed public asset directory, shared by uds_register_client()
    // and Notification::setIconUrl() so both use the same icon.
    static QString publicAssetPath();
    static QString publicAudioPath();   // ringtone, ringback, message sounds
    // file:// URI of ic_hub.png, as Notification::setIconUrl() requires (not asset:///).
    static QUrl hubIconUrl();

private slots:
    void checkLed();

private:
    Q_DISABLE_COPY(HubIntegration)

    void startLed();
    static bool anyStoredUnread();
    bb::device::Led *m_led;
    QTimer m_ledTimer;
    bool   m_ledOn;
    bool   m_foreground;

    void upsertThreadItemN(const QString &threadId, bool isGroup,
                           const QString &title, const QString &preview,
                           qint64 timestampMs, int addUnread);
    bool initFeedsAccount();
    static long long accountIdFor(const QString &threadId);
    static long long categoryIdFor(const QString &threadId);
    static const char *iconFor(const QString &threadId, bool unread, int outState);
    bool m_feedsReady;

    // The Hub instant preview (banner) shows the ACCOUNT icon, not the item icon. The account therefore
    // switches to ic_hub_unread.png while something is unread and back to ic_hub.png when all is read.
    void setAccountUnread(bool unread);
    void postAlert(const QString &threadId, bool isGroup, const QString &title, const QString &preview, qint64 timestampMs);
    void clearAlert(const QString &threadId);
    bool anyUnread();
    bool m_accountUnread;
    bool m_disabled;

    // uds_item_updated() replaces the whole record (unset fields reset to empty/0), so every update must supply all
    // current fields; this struct stores what is needed to rebuild them.
    struct ThreadItemState {
        QString title;
        QString preview;
        qint64  timestampMs;
        bool    isGroup;
        int     unread;
        int     total;
        int     outState;   // -1: the last message is theirs; else the state of ours: 0 sending, 1 sent, 2 delivered, 3 read, 4 failed
        ThreadItemState() : timestampMs(0), isGroup(false), unread(0), total(0), outState(-1) {}
    };
    QMap<QString, ThreadItemState> m_threadItemState;

    // Item state is persisted in QSettings("BerryLife","Zalo10") group "hubItems": the UI and the headless service
    // each have a HubIntegration, and a Hub action can reach the process that did not create the item.
    // Returns false if no state exists.
    bool ensureState(const QString &threadId);
    void saveState(const QString &threadId);
    void forgetState(const QString &threadId);
    bool publishState(const QString &threadId, bool notify, bool allowAdd);
    static unsigned int contextStateFor(bool unread);

    void *m_udsHandle;
    bool  m_ready;
    bool  m_initAttempted;
    // A failed init() is retried (throttled): the headless service starts at boot, when UDS may not be up yet.
    // m_initFailures counts consecutive account failures (the account is re-created only after several, see
    // init()); m_retrying guards the single re-post after a reconnect.
    qint64 m_lastInitAttemptMs;
    int    m_initFailures;
    bool   m_retrying;
    void dropConnection();   // closes the UDS handle so the next init() starts clean

    // threadId -> unread_count shown on the item, so upsertThreadItem() accumulates instead of
    // resetting to 1.
    QMap<QString, int> m_unreadCounts;
    QSet<QString> m_knownThreadIds;

    // Changing the ID forces Hub to create a clean record (Hub keeps stale accounts across reinstalls).
    static const long long ACCOUNT_ID = 424242008LL;

};

#endif
