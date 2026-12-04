#ifndef RINGTONEPLAYER_HPP
#define RINGTONEPLAYER_HPP

// Plays a short WAV in a loop with bb::multimedia::MediaPlayer: the incoming-call ringtone and the outgoing
// ringback (res_hub/). It bypasses the notification profile, so a silent mode cannot silence a ringing call.
// Errors are logged ("[Ringtone] ...") and failed() is emitted if the player errors or does not start in a few
// seconds. Files must be 16-bit PCM WAV; 32-bit float WAV is not played.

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
