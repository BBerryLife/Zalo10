#ifndef LOCKCALLOVERLAY_HPP
#define LOCKCALLOVERLAY_HPP

// Call screen above the lock screen for AutoRoot devices (UI and headless). Runs voice/lockscreen_call as root,
// writes its state file and reads back the button pressed. Adapted from MessengerX (AGPL-3.0).

#include <QObject>
#include <QString>
#include <QTimer>

class LockCallOverlay : public QObject
{
    Q_OBJECT
public:
    explicit LockCallOverlay(QObject *parent = 0);

    static bool available();
    bool launch(const QString &name, const QString &avatarPath);
    bool isActive() const { return m_active; }
    void setConnecting();                    // answered, audio not up yet
    void setConnected();
    void toggleMuted()   { m_muted = !m_muted;     write(); }
    void toggleSpeaker() { m_speaker = !m_speaker; write(); }
    bool muted() const   { return m_muted; }
    bool speaker() const { return m_speaker; }
    void close(const QString &finalState);   // "ended" (relocks), "ui_foreground", "unlock"
    void openAppWhenUnlocked();

signals:
    void action(const QString &name);        // accept, decline, hangup, mute, speaker, video, silence

private slots:
    void poll();

private:
    void write();
    static QString rootShell();

    QTimer  m_poll;
    QString m_state, m_name, m_avatar;
    qint64  m_connectedTs;
    int     m_openTicks;                     // > 0 while waiting for the unlock
    bool    m_active, m_muted, m_speaker;
};

#endif
