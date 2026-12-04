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
}

bool ApplicationUI::getDarkTheme()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("darkTheme", false).toBool();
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

void ApplicationUI::setEmojiExplorer(bool on)
{
    QSettings settings("BerryLife", "Zalo10");
    settings.setValue("emojiExplorer", on);
    settings.sync();
    emit emojiExplorerChanged(on);
}

bool ApplicationUI::getEmojiExplorer()
{
    QSettings settings("BerryLife", "Zalo10");
    return settings.value("emojiExplorer", false).toBool();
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
// "en" just removes the translator; "system" follows the device language (Zalo10_vi.qm for vi_VN, etc.).
void ApplicationUI::onSystemLanguageChanged()
{
    QCoreApplication::instance()->removeTranslator(m_pTranslator);
    QString lang = getLanguage();
    if (lang == "en") return;
    QString locale = (lang.isEmpty() || lang == "system") ? QLocale().name() : lang;
    const bool vi = locale.startsWith("vi");

    QStringList dirs;
    dirs << "app/native/qm" << (QCoreApplication::applicationDirPath() + "/qm");
    // Vietnamese: Zalo10_vi.qm is built by the NDK's lrelease; Zalo10_vi_q5.qm is a spare copy made with another
    // lrelease. Each file is probed with a known string so one that loads but translates nothing is skipped.
    QStringList names;
    if (vi) names << "Zalo10_vi" << "Zalo10_vi_q5";
    else    names << QString("Zalo10_%1").arg(locale);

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
            if (vi) {
                const QString probe = m_pTranslator->translate("GeneralPage", "Language");
                qDebug() << "[I18n] probe" << names[n] << "->" << probe;
                if (probe.isEmpty() || probe == "Language") continue;
            }
            loaded = true;
            qDebug() << "[I18n] using" << names[n] << "from" << dirs[d];
        }
    }
    qDebug() << "[I18n] language" << lang << "locale" << locale << (loaded ? "loaded" : "NOT loaded");
    if (loaded)
        QCoreApplication::instance()->installTranslator(m_pTranslator);
}
