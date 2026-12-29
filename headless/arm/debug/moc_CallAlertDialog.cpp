/****************************************************************************
** Meta object code from reading C++ file 'CallAlertDialog.hpp'
**
** Created by: The Qt Meta Object Compiler version 63 (Qt 4.8.6)
**
** WARNING! All changes made in this file will be lost!
*****************************************************************************/

#include "../../../src/core/voice/CallAlertDialog.hpp"
#if !defined(Q_MOC_OUTPUT_REVISION)
#error "The header file 'CallAlertDialog.hpp' doesn't include <QObject>."
#elif Q_MOC_OUTPUT_REVISION != 63
#error "This file was generated using the moc from 4.8.6. It"
#error "cannot be used with the include files from this version of Qt."
#error "(The moc has changed too much.)"
#endif

QT_BEGIN_MOC_NAMESPACE
static const uint qt_meta_data_CallAlertDialog[] = {

 // content:
       6,       // revision
       0,       // classname
       0,    0, // classinfo
      10,   14, // methods
       0,    0, // properties
       0,    0, // enums/sets
       0,    0, // constructors
       0,       // flags
       5,       // signalCount

 // signals: signature, parameters, type, tag, flags
      17,   16,   16,   16, 0x05,
      28,   16,   16,   16, 0x05,
      39,   16,   16,   16, 0x05,
      57,   16,   16,   16, 0x05,
      76,   16,   16,   16, 0x05,

 // slots: signature, parameters, type, tag, flags
      94,   90,   16,   16, 0x08,
     143,  136,   16,   16, 0x08,
     206,   16,   16,   16, 0x08,
     225,  136,   16,   16, 0x08,
     276,   16,   16,   16, 0x08,

       0        // eod
};

static const char qt_meta_stringdata_CallAlertDialog[] = {
    "CallAlertDialog\0\0accepted()\0declined()\0"
    "hangupRequested()\0openAppRequested()\0"
    "unavailable()\0key\0"
    "onMuteKey(bb::multimedia::MediaKey::Type)\0"
    "result\0"
    "onNotificationFinished(bb::platform::NotificationResult::Type)\0"
    "onRingtoneFailed()\0"
    "onSystemFinished(bb::system::SystemUiResult::Type)\0"
    "onRenotify()\0"
};

void CallAlertDialog::qt_static_metacall(QObject *_o, QMetaObject::Call _c, int _id, void **_a)
{
    if (_c == QMetaObject::InvokeMetaMethod) {
        Q_ASSERT(staticMetaObject.cast(_o));
        CallAlertDialog *_t = static_cast<CallAlertDialog *>(_o);
        switch (_id) {
        case 0: _t->accepted(); break;
        case 1: _t->declined(); break;
        case 2: _t->hangupRequested(); break;
        case 3: _t->openAppRequested(); break;
        case 4: _t->unavailable(); break;
        case 5: _t->onMuteKey((*reinterpret_cast< bb::multimedia::MediaKey::Type(*)>(_a[1]))); break;
        case 6: _t->onNotificationFinished((*reinterpret_cast< bb::platform::NotificationResult::Type(*)>(_a[1]))); break;
        case 7: _t->onRingtoneFailed(); break;
        case 8: _t->onSystemFinished((*reinterpret_cast< bb::system::SystemUiResult::Type(*)>(_a[1]))); break;
        case 9: _t->onRenotify(); break;
        default: ;
        }
    }
}

const QMetaObjectExtraData CallAlertDialog::staticMetaObjectExtraData = {
    0,  qt_static_metacall 
};

const QMetaObject CallAlertDialog::staticMetaObject = {
    { &QObject::staticMetaObject, qt_meta_stringdata_CallAlertDialog,
      qt_meta_data_CallAlertDialog, &staticMetaObjectExtraData }
};

#ifdef Q_NO_DATA_RELOCATION
const QMetaObject &CallAlertDialog::getStaticMetaObject() { return staticMetaObject; }
#endif //Q_NO_DATA_RELOCATION

const QMetaObject *CallAlertDialog::metaObject() const
{
    return QObject::d_ptr->metaObject ? QObject::d_ptr->metaObject : &staticMetaObject;
}

void *CallAlertDialog::qt_metacast(const char *_clname)
{
    if (!_clname) return 0;
    if (!strcmp(_clname, qt_meta_stringdata_CallAlertDialog))
        return static_cast<void*>(const_cast< CallAlertDialog*>(this));
    return QObject::qt_metacast(_clname);
}

int CallAlertDialog::qt_metacall(QMetaObject::Call _c, int _id, void **_a)
{
    _id = QObject::qt_metacall(_c, _id, _a);
    if (_id < 0)
        return _id;
    if (_c == QMetaObject::InvokeMetaMethod) {
        if (_id < 10)
            qt_static_metacall(this, _c, _id, _a);
        _id -= 10;
    }
    return _id;
}

// SIGNAL 0
void CallAlertDialog::accepted()
{
    QMetaObject::activate(this, &staticMetaObject, 0, 0);
}

// SIGNAL 1
void CallAlertDialog::declined()
{
    QMetaObject::activate(this, &staticMetaObject, 1, 0);
}

// SIGNAL 2
void CallAlertDialog::hangupRequested()
{
    QMetaObject::activate(this, &staticMetaObject, 2, 0);
}

// SIGNAL 3
void CallAlertDialog::openAppRequested()
{
    QMetaObject::activate(this, &staticMetaObject, 3, 0);
}

// SIGNAL 4
void CallAlertDialog::unavailable()
{
    QMetaObject::activate(this, &staticMetaObject, 4, 0);
}
QT_END_MOC_NAMESPACE
