#include "RingtonePlayer.hpp"

#include <bb/multimedia/MediaPlayer>
#include <bb/multimedia/RepeatMode>

#include <QDebug>
#include <QUrl>
#include <QFile>
#include <QDateTime>

RingtonePlayer::RingtonePlayer(QObject *parent)
    : QObject(parent)
    , m_player(0)
    , m_wanted(false)
    , m_reported(false)
    , m_lastStartMs(0)
    , m_quickRestarts(0)
{
    m_watchdog.setSingleShot(true);
    m_watchdog.setInterval(3000);
    connect(&m_watchdog, SIGNAL(timeout()), this, SLOT(onWatchdog()));
}

RingtonePlayer::~RingtonePlayer()
{
    stop();
}

void RingtonePlayer::start(const QString &file, const QString &tag)
{
    if (m_wanted) return;
    m_wanted = true;
    m_reported = false;
    m_quickRestarts = 0;
    m_file = file;
    m_tag = tag;
    qDebug() << "[Ringtone]" << m_tag << "start" << m_file << "exists=" << QFile::exists(m_file);

    if (!m_player) {
        m_player = new bb::multimedia::MediaPlayer(this);
        connect(m_player, SIGNAL(mediaStateChanged(bb::multimedia::MediaState::Type)),
                this, SLOT(onStateChanged(bb::multimedia::MediaState::Type)));
        connect(m_player, SIGNAL(error(bb::multimedia::MediaError::Type, unsigned int)),
                this, SLOT(onError(bb::multimedia::MediaError::Type, unsigned int)));
        m_player->setRepeatMode(bb::multimedia::RepeatMode::Track);
        m_player->setVolume(1.0);
    }
    m_player->setSourceUrl(QUrl::fromLocalFile(m_file));
    startPlayback();
    m_watchdog.start();
}

void RingtonePlayer::startPlayback()
{
    m_lastStartMs = QDateTime::currentMSecsSinceEpoch();
    const bb::multimedia::MediaError::Type e = m_player->play();
    qDebug() << "[Ringtone]" << m_tag << "play() ->" << (int)e << "(0 = none)";
}

void RingtonePlayer::stop()
{
    m_watchdog.stop();
    if (!m_wanted && !m_player) return;
    if (m_wanted) qDebug() << "[Ringtone]" << m_tag << "stop";
    m_wanted = false;
    if (m_player) m_player->stop();
}

void RingtonePlayer::onStateChanged(bb::multimedia::MediaState::Type state)
{
    qDebug() << "[Ringtone]" << m_tag << "state" << (int)state << "(0 unprepared, 1 prepared, 2 started, 3 paused, 4 stopped)";
    if (!m_wanted) return;
    if (state == bb::multimedia::MediaState::Started) {
        m_watchdog.stop();
        return;
    }
    if (state == bb::multimedia::MediaState::Stopped) {
        // The repeat mode should loop it; if it ends anyway while the call still rings, start it again. A file that
        // ends at once, again and again, is broken: stop trying.
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        if (now - m_lastStartMs < 400) {
            if (++m_quickRestarts > 3) {
                qWarning() << "[Ringtone]" << m_tag << "ends at once, giving up";
                m_wanted = false;
                m_watchdog.stop();
                if (!m_reported) { m_reported = true; emit failed(); }
                return;
            }
        } else {
            m_quickRestarts = 0;
        }
        startPlayback();
    }
}

void RingtonePlayer::onError(bb::multimedia::MediaError::Type error, unsigned int position)
{
    qWarning() << "[Ringtone]" << m_tag << "media error" << (int)error << "at" << position;
    if (!m_reported) { m_reported = true; emit failed(); }
}

void RingtonePlayer::onWatchdog()
{
    if (!m_wanted || !m_player) return;
    if (m_player->mediaState() == bb::multimedia::MediaState::Started) return;
    qWarning() << "[Ringtone]" << m_tag << "not playing after 3 s, state" << (int)m_player->mediaState();
    if (!m_reported) { m_reported = true; emit failed(); }
}
