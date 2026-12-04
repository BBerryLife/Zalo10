#include "VoiceCallBridge.hpp"
#include "VideoCallMedia.hpp"
#include "CallAlertDialog.hpp"
#include "../HubIntegration.hpp"
#include "../ServiceHandoff.hpp"
#include "../ZaloService.hpp"
#include "../../utils/json/ZaloMessageJson.hpp"

#include <bb/cascades/Application>
#include <bb/cascades/Window>
#include <bb/cascades/ScreenIdleMode>
#include "RingtonePlayer.hpp"

#include <QLocalSocket>
#include <QProcess>
#include <QSettings>
#include <QDir>
#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QDateTime>
#include <QUrl>
#include <QTimer>
#include <QDebug>
#include "VoiceCallBridgeInternal.hpp"

using namespace voicebridge;

// Received video arrives up to ~15 times a second as {"data": "<base64>", "event": "remote_video", "key": b}
// (the engine writes sorted keys). It is read here directly: a general JSON parse of a 20-300 KB
// line per frame would cost more than decoding the picture.
bool VoiceCallBridge::handleRemoteVideoLine(const QByteArray &line)
{
    static const QByteArray head("{\"data\": \"");
    if (!line.startsWith(head) || line.indexOf("\"event\": \"remote_video\"") < 0)
        return false;
    const int end = line.indexOf('"', head.size());
    if (end < 0) return true;
    if (m_video && m_videoRunning) {
        const bool key = line.endsWith("\"key\": true}");
        m_videoMedia->pushRemote(key, QByteArray::fromBase64(line.mid(head.size(), end - head.size())));
    }
    return true;
}

void VoiceCallBridge::onLocalVideo(bool key, const QByteArray &h264)
{
    if (!m_video || m_state != "connected" || !m_cameraWanted) return;
    if (m_socket->state() != QLocalSocket::ConnectedState) return;
    // The engine accepts at most 350000 base64 characters per frame.
    QByteArray b64 = h264.toBase64();
    if (b64.size() > 350000) return;
    // Built by hand for the same reason as handleRemoteVideoLine().
    QByteArray line;
    line.reserve(b64.size() + 64);
    line.append("{\"action\":\"video_frame\",\"key\":");
    line.append(key ? "true" : "false");
    line.append(",\"data\":\"");
    line.append(b64);
    line.append("\"}\n");
    m_socket->write(line);
}

void VoiceCallBridge::onKeyframeNeeded()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (now - m_lastKeyReqMs < 1000) return;       // the engine also limits PLIs to one a second
    m_lastKeyReqMs = now;
    QVariantMap f; f["action"] = "video_keyframe";
    sendFrame(f);
}

// Camera and decoding run only while a video call is connected.
void VoiceCallBridge::updateVideoMedia()
{
    const bool want = m_video && m_state == "connected";
    if (want && !m_videoRunning) {
        if (!m_videoMedia->load(engineDir())) {
            qDebug() << "[Video] video libraries unavailable; continuing as a voice call";
            return;
        }
        m_videoRunning = true;
        m_videoMedia->start();
        if (m_cameraWanted && !m_videoMedia->startCamera(true) && !m_videoMedia->startCamera(false)) {
            m_cameraWanted = false;
            QVariantMap f; f["action"] = "camera_off";
            sendFrame(f);
        }
        onKeyframeNeeded();
        emit cameraChanged();
    } else if (!want && m_videoRunning) {
        qDebug() << "[Video] call counters:" << m_videoMedia->counters();
        m_videoRunning = false;
        m_videoMedia->stop();
        emit cameraChanged();
    }
}

bool VoiceCallBridge::cameraOn() const { return m_videoRunning && m_videoMedia->cameraOn(); }
bool VoiceCallBridge::frontCamera() const { return m_videoMedia->frontCamera(); }
bool VoiceCallBridge::hasRemoteVideo() const { return m_videoRunning && m_videoMedia->hasRemote(); }
QVariant VoiceCallBridge::remoteFrame() const { return m_videoMedia->remoteImage(); }
QVariant VoiceCallBridge::localFrame() const { return m_videoMedia->localImage(); }
bool VoiceCallBridge::previewMirror() const { return m_videoMedia->previewMirror(); }

void VoiceCallBridge::setCameraOn(bool on)
{
    if (!m_video) return;
    m_cameraWanted = on;
    if (!m_videoRunning) { emit cameraChanged(); return; }
    if (on) {
        if (!m_videoMedia->startCamera(m_videoMedia->frontCamera())) {
            m_cameraWanted = false;
            emit cameraChanged();
        }
    } else {
        m_videoMedia->stopCamera();
        QVariantMap f; f["action"] = "camera_off";
        sendFrame(f);
    }
}

void VoiceCallBridge::switchCamera()
{
    if (!m_videoRunning || !m_videoMedia->cameraOn()) return;
    const bool front = !m_videoMedia->frontCamera();
    m_videoMedia->stopCamera();
    if (!m_videoMedia->startCamera(front) && !m_videoMedia->startCamera(!front)) {
        m_cameraWanted = false;
        QVariantMap f; f["action"] = "camera_off";
        sendFrame(f);
    }
}
