#ifndef ZALO10_CALL_ENGINE_HOST_INTERNAL_HPP
#define ZALO10_CALL_ENGINE_HOST_INTERNAL_HPP

// Timing and size limits shared by the CallEngineHost_*.cpp files.

namespace callengine {

const int kMaxConnectTries = 25;       // 25 * 300 ms: python3.2 + session_probe start slowly
const int kMaxFrame = 1024 * 1024;
const int kStaleMs = 60000;            // same limit as callcore.py
const int kGuardMs = 45000;            // request shown, engine never confirmed it (a call rings for ~45 s)
const int kAcceptWatchdogMs = 5000;    // accepted, the app should be up by now
const int kIdleQuitMs = 2500;

} // namespace callengine

#endif
