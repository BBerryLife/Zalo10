#include "ui/ActiveFrameCover.hpp"

#include <bb/cascades/AbstractCover>
#include <bb/cascades/QmlDocument>
#include <bb/device/DisplayInfo>

#include <QDebug>
#include <QSize>
#include <QString>

using namespace bb::cascades;

AbstractCover *ActiveFrameCover::create(QObject *parent)
{
    bb::device::DisplayInfo display;
    QSize px = display.pixelSize();
    int w = px.width(), h = px.height();
    if (w > h) { int t = w; w = h; h = t; }

    const QString dir = "asset:///images/ActiveFrame/";
    const QString big = dir + "activeframe_zl10_big.png";
    const QString medium = dir + "activeframe_zl10_medium.png";
    const QString small = dir + "Activeframe_zl10_Small.png";   // file name is case-sensitive on device

    // Passport: large frame -> big image, small frame -> small image. Other devices have one
    // tile, so both levels get the same image they always had (big on the tall 1280 px
    // screens, medium on the 720x720 ones).
    QString large, little;
    if (w >= 1440) {
        large = big;
        little = small;
    } else if (h >= 1280) {
        large = big;
        little = big;
    } else {
        large = medium;
        little = medium;
    }

    QmlDocument *qml = QmlDocument::create("asset:///ActiveFrameCover.qml").parent(parent);
    AbstractCover *cover = qml->createRootObject<AbstractCover>();
    if (cover) {
        cover->setProperty("largeImage", large);
        cover->setProperty("smallImage", little);
    } else {
        qDebug() << "[ActiveFrame] ActiveFrameCover.qml failed to load";
    }
    return cover;
}
