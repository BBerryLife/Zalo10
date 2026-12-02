#ifndef RINGTONEPLAYER_HPP
#define RINGTONEPLAYER_HPP

// Plays a short WAV in a loop with bb::multimedia::MediaPlayer: the incoming-call ringtone (res_hub/ringtone.wav) and
// the ringback of an outgoing call (res_hub/ringback.wav). It goes through the media player, the clean path, not
// through the notification profile (a silent/denied notification mode must not silence a ringing call) and not through
// the engine's raw PCM writes (they crackled).
//
// Everything that can go wrong is logged ("[Ringtone] ..."), and failed() is emitted when the player reports an error
// or does not start within a few seconds, so the owner can fall back to something else.
//
// Files must be PCM 16-bit WAV: a 32-bit float WAV (the first ringback.wav) is not played by the media player.

#include <QObject>
#include <QString>
#include <QTimer>

#include <bb/multimedia/MediaState>
#include <bb/multimedia/MediaError>

namespace bb { namespace multimedia { class MediaPlayer; } }

class RingtonePlayer : public QObject
{
    Q_OBJECT
public:
    explicit RingtonePlayer(QObject *parent = 0);
    virtual ~RingtonePlayer();

    // `tag` is only for the log. No-op while it is already playing.
    void start(const QString &file, const QString &tag);
    void stop();
    bool isWanted() const { return m_wanted; }

signals:
    void failed();

private slots:
    void onStateChanged(bb::multimedia::MediaState::Type state);
    void onError(bb::multimedia::MediaError::Type error, unsigned int position);
    void onWatchdog();

private:
    void startPlayback();

    bb::multimedia::MediaPlayer *m_player;
    bool    m_wanted;
    bool    m_reported;
    QString m_file;
    QString m_tag;
    qint64  m_lastStartMs;
    int     m_quickRestarts;
    QTimer  m_watchdog;
};

#endif
