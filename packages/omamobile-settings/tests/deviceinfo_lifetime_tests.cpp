// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marsel Nenaj
#include "deviceinfocontroller.h"
#include <QtTest>
#include <QElapsedTimer>
#include <cerrno>
#include <signal.h>

class DeviceInfoLifetimeTests : public QObject {
    Q_OBJECT
private slots:
    void activeQueryIsReapedBeforeTimerDestruction() {
        QObject observer;
        bool timerDestroyed = false;
        bool finishedAfterTimerDestroyed = false;
        int finished = 0;
        auto *controller = new DeviceInfoController(true);
        QSignalSpy changed(controller, &DeviceInfoController::changed);
        connect(&controller->m_timeout, &QObject::destroyed, &observer, [&] {
            timerDestroyed = true;
        });
        connect(&controller->m_query, &QProcess::finished, &observer, [&] {
            ++finished;
            finishedAfterTimerDestroyed = timerDestroyed;
        });
        // No controller refresh: the owned child is harmless fixture work.
        controller->m_query.start("/usr/bin/python3", {"-c", "import time; time.sleep(5)"});
        QVERIFY(controller->m_query.waitForStarted(1000));
        const auto pid = controller->m_query.processId();
        QVERIFY(pid > 0);
        controller->m_timeout.start(3500);
        QElapsedTimer elapsed;
        elapsed.start();
        delete controller;
        QVERIFY(elapsed.elapsed() < 2000);
        QVERIFY(timerDestroyed);
        QCOMPARE(finished, 1);
        QVERIFY(!finishedAfterTimerDestroyed);
        QCOMPARE(changed.size(), 0);
        errno = 0;
        QCOMPARE(::kill(static_cast<pid_t>(pid), 0), -1);
        QCOMPARE(errno, ESRCH);
    }
    // The About page model: `omamobile-version --json` folds into the info map (page model test)
    void versionJsonFillsThePageModel() {
        QVariantMap info;
        const QByteArray json = R"({"headline":"omamobile on OnePlus 7T (hotdogb): device 0.1.0-22 \u00b7 shell 0.2.182-1.15 \u00b7 kernel r8",
          "codename":"hotdogb","device":"0.1.0-22","shell":"0.2.182-1.15","settings":"0.2.0-9","omarchy":"4.1.0-1",
          "kernel":"7.0.0-sm8150-omamobile-r8","channel":"testing","channels":{"omamobile-sm8150":"testing","omamobile":"stable"},
          "last_update":"2026-12-20T18:01:33+0530","pending":54,"text":"report",
          "packages":{"omamobile-shell":"0.2.182-1.15","omamobile-voice":"0.1.1-1"}})";
        DeviceInfoController::applyVersionJson(info, json);
        QVERIFY(info["headline"].toString().startsWith("omamobile on OnePlus 7T (hotdogb)"));
        QCOMPARE(info["shellVersion"].toString(), QString("0.2.182-1.15"));
        QCOMPARE(info["omarchyVersion"].toString(), QString("4.1.0-1"));
        QCOMPARE(info["channel"].toString(), QString("testing"));
        QCOMPARE(info["channelDetail"].toString(), QString("stable (omamobile), testing (omamobile-sm8150)"));
        QCOMPARE(info["lastUpdate"].toString(), QString("2026-12-20 18:01 +0530"));
        QCOMPARE(info["pendingText"].toString(), QString("54 updates available"));
        QCOMPARE(info["packages"].toList().size(), 2);
        QCOMPARE(info["packages"].toList().at(0).toMap()["name"].toString(), QString("omamobile-shell"));
        QCOMPARE(info["report"].toString(), QString("report"));
        // unknown pending is blank, not "0 updates"; 0 reads "Up to date"; garbage leaves the model alone
        DeviceInfoController::applyVersionJson(info, R"({"pending":null})");
        QVERIFY(info["pendingText"].toString().isEmpty());
        DeviceInfoController::applyVersionJson(info, R"({"pending":0})");
        QCOMPARE(info["pendingText"].toString(), QString("Up to date"));
        QVariantMap untouched;
        DeviceInfoController::applyVersionJson(untouched, "not json");
        QVERIFY(untouched.isEmpty());
    }
};
QTEST_GUILESS_MAIN(DeviceInfoLifetimeTests)
#include "deviceinfo_lifetime_tests.moc"
