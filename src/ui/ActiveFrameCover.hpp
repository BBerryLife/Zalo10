#ifndef ACTIVEFRAMECOVER_HPP_
#define ACTIVEFRAMECOVER_HPP_

#include <QObject>

namespace bb { namespace cascades { class AbstractCover; } }

// Builds the active frame (minimised-app tile) from assets/ActiveFrameCover.qml, a MultiCover:
// on the BlackBerry Passport the OS uses the High level for the large frame (440x486) and the
// Medium level for the small frame (440x196) once many apps are minimised.
class ActiveFrameCover
{
public:
    // Returns 0 if the QML fails to load. `parent` owns the QmlDocument.
    static bb::cascades::AbstractCover *create(QObject *parent);
};

#endif
