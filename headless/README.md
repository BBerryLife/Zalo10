# Zalo10Headless
Zalo10's headless service: keeps the Zalo WebSocket running even when the app UI is completely closed so you can still receive messages
and push them into BlackBerry Hub. Reuses `ZaloService` from the Zalo10 sources (`../src`),
so it lives in `headless/` inside the Zalo10 repo. When the UI is open, the service hands over the WebSocket (see `src/core/ServiceHandoff.hpp` in `../src`). Packaged together into Zalo10's .bar (see `../bar-descriptor.xml`).

## Calls while the app is closed

`CallEngineHost` (in `../src/core/voice`, built into this service) handles Zalo call frames while the UI is closed:
it starts the voice engine, so the ringtone starts at once, and shows the system Accept / Decline dialog
(`CallAlertDialog`). Accept answers in the engine and opens the app; Decline signals the decline to Zalo and opens nothing.
See `../voice/README.md`. The service needs `post_notification` (already declared) for the dialog.
