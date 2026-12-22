# SPDX-License-Identifier: MIT
QT += core gui testlib qml
CONFIG += testcase c++17 console no_include_pwd
TARGET = settings-store-watch-tests
TEMPLATE = app
INCLUDEPATH += ../app
include(../version.pri)
SOURCES += store_watch_tests.cpp ../app/settingsstore.cpp
HEADERS += ../app/settingsstore.h
DEFINES += SOURCE_DIR=\\\"$$PWD/..\\\"
