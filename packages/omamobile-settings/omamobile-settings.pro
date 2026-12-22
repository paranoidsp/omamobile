# SPDX-License-Identifier: MIT
QT += core gui qml quick quickcontrols2 dbus svg
# qtquickcompiler: the QML is compiled into the binary, not on the phone at every first start after an update
CONFIG += c++17 release no_include_pwd qtquickcompiler
TEMPLATE = app
TARGET = omamobile-settings
INCLUDEPATH += $$PWD/app
HEADERS += app/backend.h app/deviceinfocontroller.h app/actionrunner.h app/settingsstore.h
SOURCES += app/main.cpp app/backend.cpp app/deviceinfocontroller.cpp app/actionrunner.cpp app/settingsstore.cpp
RESOURCES += app/resources.qrc
include(version.pri)

HEADERS += app/themetokens.h
