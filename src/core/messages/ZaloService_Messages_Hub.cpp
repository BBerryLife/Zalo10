#include "core/messages/MessagesCommon.hpp"

void ZaloService::sendHubNotification(const QString &title, const QString &body, const QString &threadId, bool isGroup)
{
    // No bb::platform::Notification here: UDS items always create a Hub row, so a parallel notify() would duplicate
    // it. The UDS item with notification_state=true handles banner, sound and preview.
    m_hub->upsertThreadItem(threadId, isGroup, title, body, QDateTime::currentMSecsSinceEpoch());
}

// Banner via NotificationDialog, separate from sendHubNotification(): notification banners only show while the
// app is in the background, a dialog appears at once. Tapping it foregrounds the app; threadId/isGroup are
// unused (kept symmetrical).
void ZaloService::sendBannerNotification(const QString &title, const QString &body, const QString &threadId, bool isGroup)
{
    Q_UNUSED(threadId);
    Q_UNUSED(isGroup);

    if (!m_appForeground) {
        return;
    }

    bb::platform::NotificationDialog *dlg = new bb::platform::NotificationDialog(this);
    dlg->setTitle(title);
    dlg->setBody(body);

    connect(dlg, SIGNAL(finished(bb::platform::NotificationResult::Type)),
            dlg, SLOT(deleteLater()));

    dlg->show();
}

QString ZaloService::hubTitleFor(const QString &threadId, bool isGroup, const QString &senderName)
{
    const QString fallback = QString::fromLatin1("Zalo10");
    if (isGroup) {
        QString g = m_groupNames.value(threadId);
        if (g.isEmpty()) {   // the service process does not fetch the group list: read the shared cache
            g = cachedGroupInfo(threadId)["name"].toString();
            if (!g.isEmpty()) m_groupNames[threadId] = g;
        }
        if (!g.isEmpty()) return g;
        if (m_loggedIn && !m_hubNameAsked.contains(threadId)) {   // never seen: ask Zalo, the Hub item is renamed on reply
            m_hubNameAsked.insert(threadId);
            fetchGroupInfo(threadId);
        }
        const QString prev = hubThreadTitle(threadId);
        return (prev.isEmpty() || prev == fallback) ? QString::fromLatin1("Group") : prev;
    }
    // One-to-one: the thread id is the other person's uid. The wire dName is only a last resort (it can carry our
    // own name in some echoes).
    QString name = memberDisplayName(threadId);
    if (name.isEmpty() && !senderName.isEmpty() && senderName != QLatin1String("Unknown") && !QRegExp("^[0-9]+$").exactMatch(senderName))
        name = senderName;
    return name.isEmpty() ? fallback : name;
}

QString ZaloService::hubThreadTitle(const QString &threadId) const
{
    return m_hub ? m_hub->titleFor(threadId) : QString();
}

// One-line preview of a message for the Hub (same wording as the incoming-message notification).
QString ZaloService::hubPreviewFor(int mt, const QString &content)
{
    QString msgPreview;
    if (mt == 2) {
        msgPreview = "[Photo]";
    } else if (mt == 3) {
        QString fn;
        int fi = content.indexOf("\"fileName\":\"");
        if (fi >= 0) {
            fi += 12;
            int fe = content.indexOf("\"", fi);
            if (fe > fi) fn = content.mid(fi, fe - fi);
        }
        const QString ext = fn.section('.', -1).toLower();
        if (ext == "mp4" || ext == "mov" || ext == "3gp" || ext == "mkv") msgPreview = "[Video]";
        else if (fn.startsWith("Voice_")) msgPreview = "[Voice]";
        else msgPreview = fn.isEmpty() ? "[File]" : ("[File] " + fn);
    } else if (mt == 4) {
        bool missed = content.contains("\"callResult\":\"missed\"");
        bool video  = content.contains("\"callKind\":\"video\"");
        msgPreview = missed ? (video ? "Missed video call" : "Missed call")
                            : (video ? "Video call" : "Voice call");
    } else if (mt == 5) {
        msgPreview = "[Sticker]";
    } else if (mt == 6) {
        QString lt;
        int li = content.indexOf("\"linkTitle\":\"");
        if (li >= 0) {
            li += 13;
            int le = content.indexOf("\"", li);
            if (le > li) lt = content.mid(li, le - li);
        }
        msgPreview = lt.isEmpty() ? "[Link]" : lt.left(80);
    } else if (content.trimmed().startsWith("{") && (content.contains("\"href\"") || content.contains("\"thumb\""))) {
        msgPreview = "[Attachment]";   // a media type this app does not know yet: never show its raw JSON
    } else {
        msgPreview = content.left(80);
    }
    if (msgPreview.isEmpty()) msgPreview = "[Message]";
    return msgPreview;
}

void ZaloService::hubNoteOutgoing(const QString &threadId, int msgType, const QString &content)
{
    if (!m_hub) return;
    m_hub->noteOutgoing(threadId, QString("You: ") + hubPreviewFor(msgType, content),
                        QDateTime::currentMSecsSinceEpoch());
}

void ZaloService::hubAdvanceOutgoing(const QString &threadId, int state)
{
    if (m_hub) m_hub->advanceOutgoingState(threadId, state);
}

bool ZaloService::isGroupHubThread(const QString &threadId) const
{
    if (!m_hub) return false;
    return m_hub->isGroupThread(threadId);
}

bool ZaloService::handleHubAction(const QString &action, const QString &threadId)
{
    if (!m_hub || threadId.isEmpty() || !HubIntegration::isItemAction(action)) return false;

    if (HubIntegration::isFeedId(threadId)) {
        // Feed item: local Hub state only, nothing to tell Zalo.
        if (action == QLatin1String(HubIntegration::ACTION_MARK_READ))        m_hub->markThreadRead(threadId);
        else if (action == QLatin1String(HubIntegration::ACTION_MARK_UNREAD)) m_hub->markThreadUnread(threadId);
        else if (action == QLatin1String(HubIntegration::ACTION_DELETE))      m_hub->removeThreadItem(threadId);
        return true;
    }

    if (action == QLatin1String(HubIntegration::ACTION_MARK_READ)) {
        markThreadReadUser(threadId, isGroupHubThread(threadId));
    } else if (action == QLatin1String(HubIntegration::ACTION_MARK_UNREAD)) {
        markThreadUnreadUser(threadId, isGroupHubThread(threadId));
    } else if (action == QLatin1String(HubIntegration::ACTION_DELETE)) {
        m_hub->removeThreadItem(threadId);
    }
    return true;
}
