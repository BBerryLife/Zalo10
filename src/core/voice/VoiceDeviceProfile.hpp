#ifndef VOICEDEVICEPROFILE_HPP
#define VOICEDEVICEPROFILE_HPP

#include <QString>
#include <bb/device/HardwareInfo>

// One .bar for every BB10 device: the voice engine picks its audio tuning (earpiece level, level guard) from the
// model. The app (VoiceCallBridge) and the headless service (CallEngineHost) both start the engine with this
// string in ZALO10_MODEL; voice/q10media.py device_profile() maps it to "passport" (Passport, Z30) or "phone".
inline QString voiceDeviceModel()
{
    bb::device::HardwareInfo hw;
    return hw.modelNumber() + QLatin1Char(' ') + hw.modelName();
}

#endif // VOICEDEVICEPROFILE_HPP
