/****************************************************************************
** Meta object code from reading C++ file 'VideoCallMedia.hpp'
**
** Created by: The Qt Meta Object Compiler version 63 (Qt 4.8.6)
**
** WARNING! All changes made in this file will be lost!
*****************************************************************************/

#include "../../../src/core/voice/VideoCallMedia.hpp"
#if !defined(Q_MOC_OUTPUT_REVISION)
#error "The header file 'VideoCallMedia.hpp' doesn't include <QObject>."
#elif Q_MOC_OUTPUT_REVISION != 63
#error "This file was generated using the moc from 4.8.6. It"
#error "cannot be used with the include files from this version of Qt."
#error "(The moc has changed too much.)"
#endif

QT_BEGIN_MOC_NAMESPACE
static const uint qt_meta_data_VideoCallMedia[] = {

 // content:
       6,       // revision
       0,       // classname
       0,    0, // classinfo
       8,   14, // methods
       0,    0, // properties
       0,    0, // enums/sets
       0,    0, // constructors
       0,       // flags
       5,       // signalCount

 // signals: signature, parameters, type, tag, flags
      25,   16,   15,   15, 0x05,
      60,   15,   15,   15, 0x05,
      81,   15,   15,   15, 0x05,
     101,   15,   15,   15, 0x05,
     118,   15,   15,   15, 0x05,

 // slots: signature, parameters, type, tag, flags
     134,   15,   15,   15, 0x08,
     162,  147,   15,   15, 0x08,
     202,  196,   15,   15, 0x08,

       0        // eod
};

static const char qt_meta_stringdata_VideoCallMedia[] = {
    "VideoCallMedia\0\0key,h264\0"
    "localFrameEncoded(bool,QByteArray)\0"
    "remoteImageChanged()\0localImageChanged()\0"
    "keyframeNeeded()\0cameraChanged()\0"
    "pollCamera()\0which,rgba,w,h\0"
    "onDecoded(int,QByteArray,int,int)\0"
    "which\0onDecodeError(int)\0"
};

void VideoCallMedia::qt_static_metacall(QObject *_o, QMetaObject::Call _c, int _id, void **_a)
{
    if (_c == QMetaObject::InvokeMetaMethod) {
        Q_ASSERT(staticMetaObject.cast(_o));
        VideoCallMedia *_t = static_cast<VideoCallMedia *>(_o);
        switch (_id) {
        case 0: _t->localFrameEncoded((*reinterpret_cast< bool(*)>(_a[1])),(*reinterpret_cast< const QByteArray(*)>(_a[2]))); break;
        case 1: _t->remoteImageChanged(); break;
        case 2: _t->localImageChanged(); break;
        case 3: _t->keyframeNeeded(); break;
        case 4: _t->cameraChanged(); break;
        case 5: _t->pollCamera(); break;
        case 6: _t->onDecoded((*reinterpret_cast< int(*)>(_a[1])),(*reinterpret_cast< const QByteArray(*)>(_a[2])),(*reinterpret_cast< int(*)>(_a[3])),(*reinterpret_cast< int(*)>(_a[4]))); break;
        case 7: _t->onDecodeError((*reinterpret_cast< int(*)>(_a[1]))); break;
        default: ;
        }
    }
}

const QMetaObjectExtraData VideoCallMedia::staticMetaObjectExtraData = {
    0,  qt_static_metacall 
};

const QMetaObject VideoCallMedia::staticMetaObject = {
    { &QObject::staticMetaObject, qt_meta_stringdata_VideoCallMedia,
      qt_meta_data_VideoCallMedia, &staticMetaObjectExtraData }
};

#ifdef Q_NO_DATA_RELOCATION
const QMetaObject &VideoCallMedia::getStaticMetaObject() { return staticMetaObject; }
#endif //Q_NO_DATA_RELOCATION

const QMetaObject *VideoCallMedia::metaObject() const
{
    return QObject::d_ptr->metaObject ? QObject::d_ptr->metaObject : &staticMetaObject;
}

void *VideoCallMedia::qt_metacast(const char *_clname)
{
    if (!_clname) return 0;
    if (!strcmp(_clname, qt_meta_stringdata_VideoCallMedia))
        return static_cast<void*>(const_cast< VideoCallMedia*>(this));
    return QObject::qt_metacast(_clname);
}

int VideoCallMedia::qt_metacall(QMetaObject::Call _c, int _id, void **_a)
{
    _id = QObject::qt_metacall(_c, _id, _a);
    if (_id < 0)
        return _id;
    if (_c == QMetaObject::InvokeMetaMethod) {
        if (_id < 8)
            qt_static_metacall(this, _c, _id, _a);
        _id -= 8;
    }
    return _id;
}

// SIGNAL 0
void VideoCallMedia::localFrameEncoded(bool _t1, const QByteArray & _t2)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)), const_cast<void*>(reinterpret_cast<const void*>(&_t2)) };
    QMetaObject::activate(this, &staticMetaObject, 0, _a);
}

// SIGNAL 1
void VideoCallMedia::remoteImageChanged()
{
    QMetaObject::activate(this, &staticMetaObject, 1, 0);
}

// SIGNAL 2
void VideoCallMedia::localImageChanged()
{
    QMetaObject::activate(this, &staticMetaObject, 2, 0);
}

// SIGNAL 3
void VideoCallMedia::keyframeNeeded()
{
    QMetaObject::activate(this, &staticMetaObject, 3, 0);
}

// SIGNAL 4
void VideoCallMedia::cameraChanged()
{
    QMetaObject::activate(this, &staticMetaObject, 4, 0);
}
static const uint qt_meta_data_VideoDecodeThread[] = {

 // content:
       6,       // revision
       0,       // classname
       0,    0, // classinfo
       2,   14, // methods
       0,    0, // properties
       0,    0, // enums/sets
       0,    0, // constructors
       0,       // flags
       2,       // signalCount

 // signals: signature, parameters, type, tag, flags
      34,   19,   18,   18, 0x05,
      72,   66,   18,   18, 0x05,

       0        // eod
};

static const char qt_meta_stringdata_VideoDecodeThread[] = {
    "VideoDecodeThread\0\0which,rgba,w,h\0"
    "decoded(int,QByteArray,int,int)\0which\0"
    "decodeError(int)\0"
};

void VideoDecodeThread::qt_static_metacall(QObject *_o, QMetaObject::Call _c, int _id, void **_a)
{
    if (_c == QMetaObject::InvokeMetaMethod) {
        Q_ASSERT(staticMetaObject.cast(_o));
        VideoDecodeThread *_t = static_cast<VideoDecodeThread *>(_o);
        switch (_id) {
        case 0: _t->decoded((*reinterpret_cast< int(*)>(_a[1])),(*reinterpret_cast< const QByteArray(*)>(_a[2])),(*reinterpret_cast< int(*)>(_a[3])),(*reinterpret_cast< int(*)>(_a[4]))); break;
        case 1: _t->decodeError((*reinterpret_cast< int(*)>(_a[1]))); break;
        default: ;
        }
    }
}

const QMetaObjectExtraData VideoDecodeThread::staticMetaObjectExtraData = {
    0,  qt_static_metacall 
};

const QMetaObject VideoDecodeThread::staticMetaObject = {
    { &QThread::staticMetaObject, qt_meta_stringdata_VideoDecodeThread,
      qt_meta_data_VideoDecodeThread, &staticMetaObjectExtraData }
};

#ifdef Q_NO_DATA_RELOCATION
const QMetaObject &VideoDecodeThread::getStaticMetaObject() { return staticMetaObject; }
#endif //Q_NO_DATA_RELOCATION

const QMetaObject *VideoDecodeThread::metaObject() const
{
    return QObject::d_ptr->metaObject ? QObject::d_ptr->metaObject : &staticMetaObject;
}

void *VideoDecodeThread::qt_metacast(const char *_clname)
{
    if (!_clname) return 0;
    if (!strcmp(_clname, qt_meta_stringdata_VideoDecodeThread))
        return static_cast<void*>(const_cast< VideoDecodeThread*>(this));
    return QThread::qt_metacast(_clname);
}

int VideoDecodeThread::qt_metacall(QMetaObject::Call _c, int _id, void **_a)
{
    _id = QThread::qt_metacall(_c, _id, _a);
    if (_id < 0)
        return _id;
    if (_c == QMetaObject::InvokeMetaMethod) {
        if (_id < 2)
            qt_static_metacall(this, _c, _id, _a);
        _id -= 2;
    }
    return _id;
}

// SIGNAL 0
void VideoDecodeThread::decoded(int _t1, const QByteArray & _t2, int _t3, int _t4)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)), const_cast<void*>(reinterpret_cast<const void*>(&_t2)), const_cast<void*>(reinterpret_cast<const void*>(&_t3)), const_cast<void*>(reinterpret_cast<const void*>(&_t4)) };
    QMetaObject::activate(this, &staticMetaObject, 0, _a);
}

// SIGNAL 1
void VideoDecodeThread::decodeError(int _t1)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)) };
    QMetaObject::activate(this, &staticMetaObject, 1, _a);
}
QT_END_MOC_NAMESPACE
