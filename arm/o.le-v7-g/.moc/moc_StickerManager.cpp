/****************************************************************************
** Meta object code from reading C++ file 'StickerManager.hpp'
**
** Created by: The Qt Meta Object Compiler version 63 (Qt 4.8.6)
**
** WARNING! All changes made in this file will be lost!
*****************************************************************************/

#include "../../../src/core/stickers/StickerManager.hpp"
#if !defined(Q_MOC_OUTPUT_REVISION)
#error "The header file 'StickerManager.hpp' doesn't include <QObject>."
#elif Q_MOC_OUTPUT_REVISION != 63
#error "This file was generated using the moc from 4.8.6. It"
#error "cannot be used with the include files from this version of Qt."
#error "(The moc has changed too much.)"
#endif

QT_BEGIN_MOC_NAMESPACE
static const uint qt_meta_data_StickerManager[] = {

 // content:
       6,       // revision
       0,       // classname
       0,    0, // classinfo
      26,   14, // methods
       0,    0, // properties
       0,    0, // enums/sets
       0,    0, // constructors
       0,       // flags
       9,       // signalCount

 // signals: signature, parameters, type, tag, flags
      16,   15,   15,   15, 0x05,
      37,   31,   15,   15, 0x05,
      77,   60,   15,   15, 0x05,
     125,  107,   15,   15, 0x05,
     162,  155,   15,   15, 0x05,
     198,  185,   15,   15, 0x05,
     226,  155,   15,   15, 0x05,
     247,   15,   15,   15, 0x05,
     282,  266,   15,   15, 0x05,

 // slots: signature, parameters, type, tag, flags
     319,   15,   15,   15, 0x08,
     342,  335,   15,   15, 0x08,

 // methods: signature, parameters, type, tag, flags
     372,   15,   15,   15, 0x02,
     400,   15,  387,   15, 0x02,
     415,   15,  410,   15, 0x02,
     431,  155,   15,   15, 0x02,
     452,  155,   15,   15, 0x02,
     472,  155,  410,   15, 0x02,
     493,  155,  410,   15, 0x02,
     515,   15,  387,   15, 0x02,
     532,   15,  387,   15, 0x02,
     547,  155,  387,   15, 0x02,
     582,  567,   15,   15, 0x02,
     622,  611,   15,   15, 0x02,
     650,  155,  387,   15, 0x02,
     672,  155,   15,   15, 0x02,
     692,  155,   15,   15, 0x02,

       0        // eod
};

static const char qt_meta_stringdata_StickerManager[] = {
    "StickerManager\0\0catalogReady()\0error\0"
    "catalogFailed(QString)\0packId,localPath\0"
    "previewReady(QString,QString)\0"
    "packId,done,total\0packProgress(QString,int,int)\0"
    "packId\0packInstalled(QString)\0"
    "packId,error\0packFailed(QString,QString)\0"
    "packRemoved(QString)\0installedChanged()\0"
    "packId,file,url\0browseReady(QString,QString,QString)\0"
    "onJobFinished()\0errors\0"
    "onSslErrors(QList<QSslError>)\0"
    "fetchCatalog()\0QVariantList\0catalog()\0"
    "bool\0catalogLoaded()\0installPack(QString)\0"
    "removePack(QString)\0isInstalled(QString)\0"
    "isInstalling(QString)\0installedPacks()\0"
    "enabledPacks()\0stickersOf(QString)\0"
    "packId,enabled\0setPackEnabled(QString,bool)\0"
    "orderedIds\0savePackOrder(QVariantList)\0"
    "packStickers(QString)\0browsePack(QString)\0"
    "cancelBrowse(QString)\0"
};

void StickerManager::qt_static_metacall(QObject *_o, QMetaObject::Call _c, int _id, void **_a)
{
    if (_c == QMetaObject::InvokeMetaMethod) {
        Q_ASSERT(staticMetaObject.cast(_o));
        StickerManager *_t = static_cast<StickerManager *>(_o);
        switch (_id) {
        case 0: _t->catalogReady(); break;
        case 1: _t->catalogFailed((*reinterpret_cast< const QString(*)>(_a[1]))); break;
        case 2: _t->previewReady((*reinterpret_cast< const QString(*)>(_a[1])),(*reinterpret_cast< const QString(*)>(_a[2]))); break;
        case 3: _t->packProgress((*reinterpret_cast< const QString(*)>(_a[1])),(*reinterpret_cast< int(*)>(_a[2])),(*reinterpret_cast< int(*)>(_a[3]))); break;
        case 4: _t->packInstalled((*reinterpret_cast< const QString(*)>(_a[1]))); break;
        case 5: _t->packFailed((*reinterpret_cast< const QString(*)>(_a[1])),(*reinterpret_cast< const QString(*)>(_a[2]))); break;
        case 6: _t->packRemoved((*reinterpret_cast< const QString(*)>(_a[1]))); break;
        case 7: _t->installedChanged(); break;
        case 8: _t->browseReady((*reinterpret_cast< const QString(*)>(_a[1])),(*reinterpret_cast< const QString(*)>(_a[2])),(*reinterpret_cast< const QString(*)>(_a[3]))); break;
        case 9: _t->onJobFinished(); break;
        case 10: _t->onSslErrors((*reinterpret_cast< const QList<QSslError>(*)>(_a[1]))); break;
        case 11: _t->fetchCatalog(); break;
        case 12: { QVariantList _r = _t->catalog();
            if (_a[0]) *reinterpret_cast< QVariantList*>(_a[0]) = _r; }  break;
        case 13: { bool _r = _t->catalogLoaded();
            if (_a[0]) *reinterpret_cast< bool*>(_a[0]) = _r; }  break;
        case 14: _t->installPack((*reinterpret_cast< const QString(*)>(_a[1]))); break;
        case 15: _t->removePack((*reinterpret_cast< const QString(*)>(_a[1]))); break;
        case 16: { bool _r = _t->isInstalled((*reinterpret_cast< const QString(*)>(_a[1])));
            if (_a[0]) *reinterpret_cast< bool*>(_a[0]) = _r; }  break;
        case 17: { bool _r = _t->isInstalling((*reinterpret_cast< const QString(*)>(_a[1])));
            if (_a[0]) *reinterpret_cast< bool*>(_a[0]) = _r; }  break;
        case 18: { QVariantList _r = _t->installedPacks();
            if (_a[0]) *reinterpret_cast< QVariantList*>(_a[0]) = _r; }  break;
        case 19: { QVariantList _r = _t->enabledPacks();
            if (_a[0]) *reinterpret_cast< QVariantList*>(_a[0]) = _r; }  break;
        case 20: { QVariantList _r = _t->stickersOf((*reinterpret_cast< const QString(*)>(_a[1])));
            if (_a[0]) *reinterpret_cast< QVariantList*>(_a[0]) = _r; }  break;
        case 21: _t->setPackEnabled((*reinterpret_cast< const QString(*)>(_a[1])),(*reinterpret_cast< bool(*)>(_a[2]))); break;
        case 22: _t->savePackOrder((*reinterpret_cast< const QVariantList(*)>(_a[1]))); break;
        case 23: { QVariantList _r = _t->packStickers((*reinterpret_cast< const QString(*)>(_a[1])));
            if (_a[0]) *reinterpret_cast< QVariantList*>(_a[0]) = _r; }  break;
        case 24: _t->browsePack((*reinterpret_cast< const QString(*)>(_a[1]))); break;
        case 25: _t->cancelBrowse((*reinterpret_cast< const QString(*)>(_a[1]))); break;
        default: ;
        }
    }
}

const QMetaObjectExtraData StickerManager::staticMetaObjectExtraData = {
    0,  qt_static_metacall 
};

const QMetaObject StickerManager::staticMetaObject = {
    { &QObject::staticMetaObject, qt_meta_stringdata_StickerManager,
      qt_meta_data_StickerManager, &staticMetaObjectExtraData }
};

#ifdef Q_NO_DATA_RELOCATION
const QMetaObject &StickerManager::getStaticMetaObject() { return staticMetaObject; }
#endif //Q_NO_DATA_RELOCATION

const QMetaObject *StickerManager::metaObject() const
{
    return QObject::d_ptr->metaObject ? QObject::d_ptr->metaObject : &staticMetaObject;
}

void *StickerManager::qt_metacast(const char *_clname)
{
    if (!_clname) return 0;
    if (!strcmp(_clname, qt_meta_stringdata_StickerManager))
        return static_cast<void*>(const_cast< StickerManager*>(this));
    return QObject::qt_metacast(_clname);
}

int StickerManager::qt_metacall(QMetaObject::Call _c, int _id, void **_a)
{
    _id = QObject::qt_metacall(_c, _id, _a);
    if (_id < 0)
        return _id;
    if (_c == QMetaObject::InvokeMetaMethod) {
        if (_id < 26)
            qt_static_metacall(this, _c, _id, _a);
        _id -= 26;
    }
    return _id;
}

// SIGNAL 0
void StickerManager::catalogReady()
{
    QMetaObject::activate(this, &staticMetaObject, 0, 0);
}

// SIGNAL 1
void StickerManager::catalogFailed(const QString & _t1)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)) };
    QMetaObject::activate(this, &staticMetaObject, 1, _a);
}

// SIGNAL 2
void StickerManager::previewReady(const QString & _t1, const QString & _t2)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)), const_cast<void*>(reinterpret_cast<const void*>(&_t2)) };
    QMetaObject::activate(this, &staticMetaObject, 2, _a);
}

// SIGNAL 3
void StickerManager::packProgress(const QString & _t1, int _t2, int _t3)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)), const_cast<void*>(reinterpret_cast<const void*>(&_t2)), const_cast<void*>(reinterpret_cast<const void*>(&_t3)) };
    QMetaObject::activate(this, &staticMetaObject, 3, _a);
}

// SIGNAL 4
void StickerManager::packInstalled(const QString & _t1)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)) };
    QMetaObject::activate(this, &staticMetaObject, 4, _a);
}

// SIGNAL 5
void StickerManager::packFailed(const QString & _t1, const QString & _t2)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)), const_cast<void*>(reinterpret_cast<const void*>(&_t2)) };
    QMetaObject::activate(this, &staticMetaObject, 5, _a);
}

// SIGNAL 6
void StickerManager::packRemoved(const QString & _t1)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)) };
    QMetaObject::activate(this, &staticMetaObject, 6, _a);
}

// SIGNAL 7
void StickerManager::installedChanged()
{
    QMetaObject::activate(this, &staticMetaObject, 7, 0);
}

// SIGNAL 8
void StickerManager::browseReady(const QString & _t1, const QString & _t2, const QString & _t3)
{
    void *_a[] = { 0, const_cast<void*>(reinterpret_cast<const void*>(&_t1)), const_cast<void*>(reinterpret_cast<const void*>(&_t2)), const_cast<void*>(reinterpret_cast<const void*>(&_t3)) };
    QMetaObject::activate(this, &staticMetaObject, 8, _a);
}
QT_END_MOC_NAMESPACE
