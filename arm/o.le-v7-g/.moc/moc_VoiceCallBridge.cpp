/****************************************************************************
** Meta object code from reading C++ file 'VoiceCallBridge.hpp'
**
** Created by: The Qt Meta Object Compiler version 63 (Qt 4.8.6)
**
** WARNING! All changes made in this file will be lost!
*****************************************************************************/

#include "../../../src/core/voice/VoiceCallBridge.hpp"
#if !defined(Q_MOC_OUTPUT_REVISION)
#error "The header file 'VoiceCallBridge.hpp' doesn't include <QObject>."
#elif Q_MOC_OUTPUT_REVISION != 63
#error "This file was generated using the moc from 4.8.6. It"
#error "cannot be used with the include files from this version of Qt."
#error "(The moc has changed too much.)"
#endif

QT_BEGIN_MOC_NAMESPACE
static const uint qt_meta_data_VoiceCallBridge[] = {

 // content:
       6,       // revision
       0,       // classname
       0,    0, // classinfo
      33,   14, // methods
      17,  179, // properties
       0,    0, // enums/sets
       0,    0, // constructors
       0,       // flags
       8,       // signalCount

 // signals: signature, parameters, type, tag, flags
      17,   16,   16,   16, 0x05,
      27,   16,   16,   16, 0x05,
      60,   45,   16,   16, 0x05,
      91,   83,   16,   16, 0x05,
     118,  112,   16,   16, 0x05,
     145,   16,   16,   16, 0x05,
     161,   16,   16,   16, 0x05,
     182,   16,   16,   16, 0x05,

 // slots: signature, parameters, type, tag, flags
     212,  202,   16,   16, 0x0a,
     234,  202,   16,   16, 0x0a,
     264,  261,   16,   16, 0x0a,
     282,   16,   16,   16, 0x0a,
     297,   16,   16,   16, 0x0a,
     306,   16,   16,   16, 0x0a,
     321,  315,   16,   16, 0x0a,
     347,  336,   16,   16, 0x0a,
     367,   16,   16,   16, 0x0a,
     391,  383,   16,   16, 0x0a,
     421,  412,   16,   16, 0x08,
     451,   16,   16,   16, 0x08,
     470,   16,   16,   16, 0x08,
     486,   16,   16,   16, 0x08,
     506,   16,   16,   16, 0x08,
     529,   16,   16,   16, 0x08,
     544,   16,   16,   16, 0x08,
     583,  564,   16,   16, 0x08,
     614,   16,   16,   16, 0x08,
     631,   16,   16,   16, 0x08,
     649,   16,   16,   16, 0x08,
     658,   16,   16,   16, 0x08,
     674,   16,   16,   16, 0x08,
     692,   16,   16,   16, 0x08,
     706,   16,   16,   16, 0x08,

 // properties: name, type, flags
     732,  724, 0x0a495001,
     738,  724, 0x0a495001,
     745,  724, 0x0a495001,
     754,  724, 0x0a495001,
     761,  724, 0x0a495001,
     777,  772, 0x01495001,
     784,  772, 0x01495001,
     793,  772, 0x01495001,
     315,  772, 0x01495001,
     803,  772, 0x01495001,
     813,  724, 0x0a495001,
     822,  772, 0x01495001,
     828,  772, 0x01495001,
     837,  772, 0x01495001,
     849,  772, 0x01495001,
     873,  864, 0xff495001,
     885,  864, 0xff495001,

 // properties: notify_signal_id
       0,
       0,
       0,
       0,
       0,
       0,
       0,
       0,
       0,
       0,
       1,
       0,
       5,
       5,
       6,
       6,
       7,

       0        // eod
};

static const char qt_meta_stringdata_VoiceCallBridge[] = {
    "VoiceCallBridge\0\0changed()\0durationChanged()\0"
    "reason,seconds\0callEnded(QString,int)\0"
    "message\0engineError(QString)\0shape\0"
    "bringToFrontRequested(int)\0cameraChanged()\0"
    "remoteFrameChanged()\0localFrameChanged()\0"
    "peer,name\0dial(QString,QString)\0"
    "dialVideo(QString,QString)\0on\0"
    "setCameraOn(bool)\0switchCamera()\0"
    "answer()\0hangup()\0muted\0setMuted(bool)\0"
    "foreground\0setForeground(bool)\0"
    "ensureRunning()\0content\0control(QVariantMap)\0"
    "key,h264\0onLocalVideo(bool,QByteArray)\0"
    "onKeyframeNeeded()\0connectEngine()\0"
    "onEngineConnected()\0onEngineDisconnected()\0"
    "onEngineData()\0onProcessFinished()\0"
    "threadId,localPath\0onAvatarReady(QString,QString)\0"
    "onProcessError()\0onProcessOutput()\0"
    "onTick()\0onDialTimeout()\0onAppFullscreen()\0"
    "onAppHidden()\0tryBringToFront()\0QString\0"
    "state\0status\0peerName\0peerId\0peerAvatar\0"
    "bool\0active\0incoming\0connected\0available\0"
    "duration\0video\0cameraOn\0frontCamera\0"
    "hasRemoteVideo\0QVariant\0remoteFrame\0"
    "localFrame\0"
};

void VoiceCallBridge::qt_static_metacall(QObject *_o, QMetaObject::Call _c, int _id, void **_a)
{
    if (_c == QMetaObject::InvokeMetaMethod) {
        Q_ASSERT(staticMetaObject.cast(_o));
        VoiceCallBridge *_t = static_cast<VoiceCallBridge *>(_o);
        switch (_id) {
        case 0: _t->changed(); break;
        case 1: _t->durationChanged(); break;
        case 2: _t->callEnded((*reinterpret_cast< const QString(*)>(_a[1])),(*reinterpret_cast< int(*)>(_a[2]))); break;
        case 3: _t->engineError((*reinterpret_cast< const QString(*)>(_a[1]))); break;
        case 4: _t->bringToFrontRequested((*reinterpret_cast< int(*)>(_a[1]))); break;
        case 5: _t->cameraChanged(); break;
        case 6: _t->remoteFrameChanged(); break;
        case 7: _t->localFrameChanged(); break;
        case 8: _t->dial((*reinterpret_cast< const QString(*)>(_a[1])),(*reinterpret_cast< const QString(*)>(_a[2]))); break;
        case 9: _t->dialVideo((*reinterpret_cast< const QString(*)>(_a[1])),(*reinterpret_cast< const QString(*)>(_a[2]))); break;
        case 10: _t->setCameraOn((*reinterpret_cast< bool(*)>(_a[1]))); break;
        case 11: _t->switchCamera(); break;
        case 12: _t->answer(); break;
        case 13: _t->hangup(); break;
        case 14: _t->setMuted((*reinterpret_cast< bool(*)>(_a[1]))); break;
        case 15: _t->setForeground((*reinterpret_cast< bool(*)>(_a[1]))); break;
        case 16: _t->ensureRunning(); break;
        case 17: _t->control((*reinterpret_cast< const QVariantMap(*)>(_a[1]))); break;
        case 18: _t->onLocalVideo((*reinterpret_cast< bool(*)>(_a[1])),(*reinterpret_cast< const QByteArray(*)>(_a[2]))); break;
        case 19: _t->onKeyframeNeeded(); break;
        case 20: _t->connectEngine(); break;
        case 21: _t->onEngineConnected(); break;
        case 22: _t->onEngineDisconnected(); break;
        case 23: _t->onEngineData(); break;
        case 24: _t->onProcessFinished(); break;
        case 25: _t->onAvatarReady((*reinterpret_cast< const QString(*)>(_a[1])),(*reinterpret_cast< const QString(*)>(_a[2]))); break;
        case 26: _t->onProcessError(); break;
        case 27: _t->onProcessOutput(); break;
        case 28: _t->onTick(); break;
        case 29: _t->onDialTimeout(); break;
        case 30: _t->onAppFullscreen(); break;
        case 31: _t->onAppHidden(); break;
        case 32: _t->tryBringToFront(); break;
        default: ;
        }
    }
}

const QMetaObjectExtraData VoiceCallBridge::staticMetaObjectExtraData = {
    0,  qt_static_metacall 
};

const QMetaObject VoiceCallBridge::staticMetaObject = {
    { &QObject::staticMetaObject, qt_meta_stringdata_VoiceCallBridge,
      qt_meta_data_VoiceCallBridge, &staticMetaObjectExtraData }
};

#ifdef Q_NO_DATA_RELOCATION
const QMetaObject &VoiceCallBridge::getStaticMetaObject() { return staticMetaObject; }
#endif //Q_NO_DATA_RELOCATION

const QMetaObject *VoiceCallBridge::metaObject() const
{
    return QObject::d_ptr->metaObject ? QObject::d_ptr->metaObject : &staticMetaObject;
}

void *VoiceCallBridge::qt_metacast(const char *_clname)
{
    if (!_clname) return 0;
    if (!strcmp(_clname, qt_meta_stringdata_VoiceCallBridge))
        return static_cast<void*>(const_cast< VoiceCallBridge*>(this));
    return QObject::qt_metacast(_clname);
}

int VoiceCallBridge::qt_metacall(QMetaObject::Call _c, int _id, void **_a)
{
    _id = QObject::qt_metacall(_c, _id, _a);
    if (_id < 0)
        return _id;
    if (_c == QMetaObject::InvokeMetaMethod) {
        if (_id < 33)
            qt_static_metacall(this, _c, _id, _a);
        _id -= 33;
    }
#ifndef QT_NO_PROPERTIES
      else if (_c == QMetaObject::ReadProperty) {
        void *_v = _a[0];
        switch (_id) {
        case 0: *reinterpret_cast< QString*>(_v) = state(); break;
        case 1: *reinterpret_cast< QString*>(_v) = status(); break;
        case 2: *reinterpret_cast< QString*>(_v) = peerName(); break;
        case 3: *reinterpret_cast< QString*>(_v) = peerId(); break;
        case 4: *reinterpret_cast< QString*>(_v) = peerAvatar(); break;
        case 5: *reinterpret_cast< bool*>(_v) = active(); break;
        case 6: *reinterpret_cast< bool*>(_v) = incoming(); break;
        case 7: *reinterpret_cast< bool*>(_v) = connected(); break;
        case 8: *reinterpret_cast< bool*>(_v) = muted(); break;
        case 9: *reinterpret_cast< bool*>(_v) = available(); break;
        case 10: *reinterpret_cast< QString*>(_v) = duration(); break;
        case 11: *reinterpret_cast< bool*>(_v) = video(); break;
        case 12: *reinterpret_cast< bool*>(_v) = cameraOn(); break;
        case 13: *reinterpret_cast< bool*>(_v) = frontCamera(); break;
        case 14: *reinterpret_cast< bool*>(_v) = hasRemoteVideo(); break;
        case 15: *reinterpret_cast< QVariant*>(_v) = remoteFrame(); break;
        case 16: *reinterpret_cast< QVariant*>(_v) = localFrame(); break;
        }
        _id -= 17;
    } else if (_c == QMetaObject::WriteProperty) {
        _id -= 17;
    } else if (_c == QMetaObject::ResetProperty) {
        _id -= 17;
    } else if (_c == QMetaObject::QueryPropertyDesignable) {
        _id -= 17;
    } else if (_c == QMetaObject::QueryPropertyScriptable) {
        _id -= 17;
    } else if (_c == QMetaObject::QueryPropertyStored) {
        _id -= 17;
    } else if (_c == QMetaObject::QueryPropertyEditable) {
        _id -= 17;
    } else if (_c == QMetaObject::QueryPropertyUser) {
        _id -= 17;
    }
#endif // QT_NO_PROPERTIES
    return _id;
}

// SIGNAL 0
void VoiceCallBridge::changed()
{
    QMetaObject::activate(this, &staticMetaObject, 0, 0);
}

// SIGNAL 1
void VoiceCallBridge::durationChanged()
{
    QMetaObject::activate(this, &staticMetaObject, 1, 0);
}

// SIGNAL 2
void VoiceCallBridge::callEnded(const QString & _t1, int _t2)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)), const_cast<void*>(reinterpret_cast<const void*>(&_t2)) };
    QMetaObject::activate(this, &staticMetaObject, 2, _a);
}

// SIGNAL 3
void VoiceCallBridge::engineError(const QString & _t1)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)) };
    QMetaObject::activate(this, &staticMetaObject, 3, _a);
}

// SIGNAL 4
void VoiceCallBridge::bringToFrontRequested(int _t1)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)) };
    QMetaObject::activate(this, &staticMetaObject, 4, _a);
}

// SIGNAL 5
void VoiceCallBridge::cameraChanged()
{
    QMetaObject::activate(this, &staticMetaObject, 5, 0);
}

// SIGNAL 6
void VoiceCallBridge::remoteFrameChanged()
{
    QMetaObject::activate(this, &staticMetaObject, 6, 0);
}

// SIGNAL 7
void VoiceCallBridge::localFrameChanged()
{
    QMetaObject::activate(this, &staticMetaObject, 7, 0);
}
QT_END_MOC_NAMESPACE
