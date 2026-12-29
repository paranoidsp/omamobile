// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marsel Nenaj
#include "backend.h"
#include "deviceinfocontroller.h"
#include "actionrunner.h"
#include "settingsstore.h"
#include <QGuiApplication>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLocale>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <cstdio>

int main(int argc, char **argv) {
    bool preview = false, check = false, alarms = false;   // alarms: the Alarms page as an app of its own
    QString page = "root";
    for (int i = 1; i < argc; ++i) {
        const auto argument = QString::fromLocal8Bit(argv[i]);
        if (argument == "--version") {
            std::puts("omamobile-settings " OMAMOBILE_SETTINGS_VERSION);
            return 0;
        }
        else if (argument == "--preview") preview = true;
        else if (argument == "--check") check = preview = true;
        else if (argument == "--alarms") alarms = true;
        else if (argument == "--page" && i + 1 < argc) page = QString::fromLocal8Bit(argv[++i]);
        else { std::fprintf(stderr, "Usage: omamobile-settings [--page PAGE | --alarms] [--preview] [--check] [--version]\n"); return 2; }
    }
    if (check) qputenv("QT_QPA_PLATFORM", "offscreen");
    QLocale::setDefault(QLocale(QLocale::English, QLocale::UnitedStates));
    QGuiApplication app(argc, argv);
    app.setApplicationName("omamobile-settings");
    app.setApplicationVersion(QStringLiteral(OMAMOBILE_SETTINGS_VERSION));
    const QString service = alarms ? "org.omamobile.Alarms" : "org.omamobile.Settings";
    if (alarms) page = "alarms";
    app.setDesktopFileName(service);
    QQuickStyle::setStyle("Basic");
    Backend backend;
#ifdef OMAMOBILE_SETTINGS_TEST_DEVICE_INFO
    // Only the separately built test entrypoint fixes read-only model data,
    // and it never runs the backends installed on the machine
    const QString testBackends = qEnvironmentVariable("OMAMOBILE_SETTINGS_TEST_BACKENDS",
                                                      QStringLiteral("/nonexistent/omamobile-settings-test"));
    backend.setBackendDir(testBackends);
    DeviceInfoController deviceInfo(true);
#else
    DeviceInfoController deviceInfo(preview);
#endif
    if (check) {
        const auto errors = backend.catalogProblems();
        std::puts(QJsonDocument(QJsonObject{{"ok", errors.isEmpty()}, {"errors", QJsonArray::fromStringList(errors)}}).toJson(QJsonDocument::Compact).constData());
        return errors.isEmpty() ? 0 : 1;
    }
    if (!backend.catalogProblems().isEmpty()) { std::fprintf(stderr, "omamobile-settings: the page catalog has problems (omamobile-settings --check)\n"); return 2; }
    const auto resolved = backend.resolvePage(page);
    if (resolved.isEmpty()) {   // was a silent exit 2
        std::fprintf(stderr, "omamobile-settings: unknown page '%s' (pages: %s)\n", page.toLocal8Bit().constData(),
                     backend.pageNames().join(", ").toLocal8Bit().constData());
        return 2;
    }
    page = resolved;
    if (!backend.navigate(page)) return 2;
    if (alarms) backend.standAlone();
    if (!preview) {
        auto bus = QDBusConnection::sessionBus();
        if (!bus.isConnected()) return 1;
        if (!bus.registerService(service)) {
            QDBusInterface existing(service, "/Settings", "org.omamobile.Settings", bus);
            const auto reply = existing.call("Open", page);
            return reply.type() == QDBusMessage::ReplyMessage && reply.arguments().size() == 1
                && reply.arguments().first().metaType().id() == QMetaType::Bool
                && reply.arguments().first().toBool() ? 0 : 1;
        }
        if (!bus.registerObject("/Settings", &backend, QDBusConnection::ExportScriptableSlots
                                | QDBusConnection::ExportScriptableInvokables)) return 1;
    }
    ActionRunner actions;
#ifdef OMAMOBILE_SETTINGS_TEST_DEVICE_INFO
    actions.setBackendDir(testBackends);
#endif
    settingsTiming("Qt started");
    SettingsStore store;
#ifdef OMAMOBILE_SETTINGS_TEST_DEVICE_INFO
    store.setProgram(qEnvironmentVariable("OMAMOBILE_SETTINGS_TEST_CLI", QStringLiteral("/nonexistent/omamobile-set")));
#endif
    // the page the app opens on (Main.qml maps the same names: journalCategories)
    if (!alarms) store.begin(page == "display" ? "category:Display" : page == "battery" ? "category:Power & Battery" : page == "keyboard" ? "category:Keyboard" : page == "sound" ? "category:Sound & Haptics" : "home");
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("backend", &backend);
    if (!alarms) engine.rootContext()->setContextProperty("store", &store);   // without it Main.qml draws the page and nothing else
    engine.rootContext()->setContextProperty("deviceInfo", &deviceInfo);
    engine.rootContext()->setContextProperty("actions", &actions);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty()) return 1;
    settingsTiming("QML loaded");
    if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first()))
        QObject::connect(window, &QQuickWindow::frameSwapped, window, [] { settingsTiming("first frame"); }, Qt::SingleShotConnection);
    return app.exec();
}
