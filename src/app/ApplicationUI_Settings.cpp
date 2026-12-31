#include "app/ApplicationUICommon.hpp"

void ApplicationUI::setDarkTheme(bool dark)
{
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("darkTheme", dark);
    settings.sync();
    Application::instance()->themeSupport()->setVisualStyle(
        dark ? VisualStyle::Dark : VisualStyle::Bright);
    // ChatView reads getDarkTheme() once (Q_INVOKABLE, no NOTIFY), so emit a signal to
    // refresh open pages when the theme changes.
    emit darkThemeChanged(dark);
    applyCoverStyle();
}

bool ApplicationUI::getFlag(const QString &key, bool fallback)
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value(key, fallback).toBool();
}

void ApplicationUI::setFlag(const QString &key, bool value)
{
    QSettings settings("BerryLife", "Zalo10");
    if (settings.contains(key) && settings.value(key).toBool() == value) return;
    settings.setValue(key, value);
    settings.sync();
    if (key == "feedsEnabled" && m_zService) m_zService->setFeedsEnabled(value);
    if (key == "activeFrameMessages") applyCoverStyle();
    emit flagChanged(key, value);
}

void ApplicationUI::applyCoverStyle()
{
    if (!m_cover) return;
    m_cover->setProperty("dark", getDarkTheme());
    m_cover->setProperty("messagesOn", getFlag("activeFrameMessages", true));
}

void ApplicationUI::updateCover(const QVariantList &items, int unread)
{
    if (!m_cover) return;
    m_cover->setProperty("unread", unread);
    m_cover->setProperty("items", items);
}

void ApplicationUI::noteUnread(const QString &threadId, bool unread)
{
    QSettings settings("BerryLife", "Zalo10");
    const QString key = "unreadCount/" + threadId;
    if (unread) settings.setValue(key, settings.value(key, 0).toInt() + 1);
    else settings.remove(key);
}

int ApplicationUI::unreadCount(const QString &threadId)
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("unreadCount/" + threadId, 0).toInt();
}

bool ApplicationUI::getDarkTheme()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("darkTheme", false).toBool();
}

void ApplicationUI::setGridColumns(int columns)
{
    if (columns != 2 && columns != 3) columns = 4;
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("gridColumns", columns);
    settings.sync();
    emit gridColumnsChanged(columns);
}

int ApplicationUI::getGridColumns()
{
    QSettings settings("BerryLife", "Zalo10");
    const int c = settings.value("gridColumns", 4).toInt();
    return (c == 2 || c == 3) ? c : 4;
}

void ApplicationUI::setViewMode(const QString &tab, const QString &mode)
{
    QSettings settings("BerryLife", "Zalo10");
    const QString v = (mode == "list") ? "list" : "grid";
    settings.setValue("viewMode_" + tab, v);
    settings.sync();
    emit viewModeChanged(tab, v);
}

QString ApplicationUI::getViewMode(const QString &tab)
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("viewMode_" + tab, "grid").toString() == "list" ? "list" : "grid";
}

void ApplicationUI::setShowRecalledMessages(bool show)
{
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("showRecalledMessages", show);
    settings.sync();
    emit showRecalledMessagesChanged(show);
}

bool ApplicationUI::getShowRecalledMessages()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("showRecalledMessages", false).toBool();
}

void ApplicationUI::setBubbleStyle(const QString &style)
{
    const QString v = (style == "separate") ? "separate" : "merged";
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("bubbleStyle", v);
    settings.sync();
    emit bubbleStyleChanged(v);
}

QString ApplicationUI::getBubbleStyle()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("bubbleStyle", "merged").toString() == "separate" ? "separate" : "merged";
}

void ApplicationUI::setNotifySound(const QString &name)
{
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("notifySound", name);
    settings.sync();
}

QString ApplicationUI::getNotifySound()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("notifySound").toString();
}

void ApplicationUI::setCompactMode(bool compact)
{
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("compactMode", compact);
    settings.sync();
    emit compactModeChanged(compact);
}

bool ApplicationUI::getCompactMode()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("compactMode", false).toBool();
}

void ApplicationUI::setMoreEmoji(bool more)
{
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("moreEmoji", more);
    settings.sync();
    emit moreEmojiChanged(more);
}

bool ApplicationUI::getMoreEmoji()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("moreEmoji", false).toBool();
}

bool ApplicationUI::getTosAccepted()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("tosAccepted", false).toBool();
}

void ApplicationUI::setTosAccepted(bool accepted)
{
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("tosAccepted", accepted);
    settings.sync();
}

void ApplicationUI::quitApp()
{
    onManualExit();
}

QString ApplicationUI::getLanguage()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("language", "system").toString();
}

void ApplicationUI::setLanguage(const QString &lang)
{
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("language", lang);
    settings.sync();
    onSystemLanguageChanged();
}

// Also runs when the user picks a language in Settings > General. The source strings are English, so
// "en" just removes the translator; "system" follows the device language. Shipped translations (qm/Zalo10_<code>.qm):
// vi, zh (Simplified Chinese, also used for every zh_* locale), ko, ja. Any other device language stays English.
void ApplicationUI::onSystemLanguageChanged()
{
    QCoreApplication::instance()->removeTranslator(m_pTranslator);
    QString lang = getLanguage();
    if (lang == "en") return;
    QString locale = (lang.isEmpty() || lang == "system") ? QLocale().name() : lang;
    const QString code = locale.left(2).toLower();
    if (code != "vi" && code != "zh" && code != "ko" && code != "ja") {
        qDebug() << "[I18n] language" << lang << "locale" << locale << "-> English (no translation)";
        return;
    }

    QStringList dirs;
    dirs << "app/native/qm" << (QCoreApplication::applicationDirPath() + "/qm");
    // Vietnamese: Zalo10_vi.qm is built by the NDK's lrelease; Zalo10_vi_q5.qm is a spare copy made with another
    // lrelease. Each file is probed with a known string so one that loads but translates nothing is skipped.
    QStringList names;
    names << QString("Zalo10_%1").arg(code);
    if (code == "vi") names << "Zalo10_vi_q5";

    bool loaded = false;
    for (int d = 0; d < dirs.size() && !loaded; ++d) {
        qDebug() << "[I18n] qm files in" << dirs[d] << QDir(dirs[d]).entryList(QStringList("*.qm"));
        for (int n = 0; n < names.size() && !loaded; ++n) {
            if (!QDir(dirs[d]).exists(names[n] + ".qm")) continue;
            // "-" as the only search delimiter: no falling back from Zalo10_vi to Zalo10.qm (which is empty).
            if (!m_pTranslator->load(names[n], dirs[d], "-")) {
                qWarning() << "[I18n] could not read" << names[n] << "in" << dirs[d];
                continue;
            }
            const QString probe = m_pTranslator->translate("GeneralPage", "Language");
            qDebug() << "[I18n] probe" << names[n] << "->" << probe;
            if (probe.isEmpty() || probe == "Language") continue;
            loaded = true;
            qDebug() << "[I18n] using" << names[n] << "from" << dirs[d];
        }
    }
    qDebug() << "[I18n] language" << lang << "locale" << locale << (loaded ? "loaded" : "NOT loaded");
    if (loaded)
        QCoreApplication::instance()->installTranslator(m_pTranslator);
}
