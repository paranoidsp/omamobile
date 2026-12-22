// SPDX-License-Identifier: MIT
// The open app follows changes made elsewhere: a profile switch from the fleet (current.json replaced by rename)
// and a set from a shell (the repo's branch head moves). Regression settings-profile-stale (claude-persona, #41).
#include "settingsstore.h"
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

class StoreWatchTests : public QObject {
    Q_OBJECT
    QTemporaryDir m_dir;
    QString m_profileFile;
    void writeProfile(const QString &name) {   // the way fleet-agent does it: write a temp file, rename over
        const auto tmp = m_profileFile + ".new";
        QFile f(tmp);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(QStringLiteral("{\"profile\": \"%1\"}\n").arg(name).toUtf8());
        f.close();
        QFile::remove(m_profileFile);
        QVERIFY(QFile::rename(tmp, m_profileFile));
    }
private slots:
    void initTestCase() {
        QVERIFY(m_dir.isValid());
        const auto d = m_dir.path();
        for (auto s : {"schema", "state", "repo", "profile"}) QDir().mkpath(d + "/" + s);
        QFile frag(d + "/schema/10-test.toml");
        QVERIFY(frag.open(QIODevice::WriteOnly));
        frag.write("[\"test.knob\"]\ntitle = \"Knob\"\npage = \"System\"\ntype = \"bool\"\ndefault = false\n");
        frag.close();
        m_profileFile = d + "/profile/current.json";
        writeProfile("lab");
        qputenv("OMAMOBILE_SETTINGS_TEST", "1");
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", (d + "/schema").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", (d + "/schema").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_STATE", (d + "/state").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_REPO", (d + "/repo").toUtf8());
        qputenv("OMAMOBILE_PROFILE_FILE", m_profileFile.toUtf8());
        qputenv("OMAMOBILE_USER_PHONE", "op7");
        qputenv("OMAMOBILE_PROFILE_TOOL", "/nonexistent");
        qputenv("OMAMOBILE_SETTINGS_CLI", QByteArray(SOURCE_DIR "/bin/omamobile-set"));
    }
    void followsProfileAndRepo() {
        SettingsStore store;
        QTRY_VERIFY_WITH_TIMEOUT(store.ready() && !store.busy(), 20000);
        QCOMPARE(store.profile(), QStringLiteral("lab"));
        writeProfile("carry");
        QTRY_COMPARE_WITH_TIMEOUT(store.profile(), QStringLiteral("carry"), 15000);
        writeProfile("lab");   // and back: the watch survives the rename
        QTRY_COMPARE_WITH_TIMEOUT(store.profile(), QStringLiteral("lab"), 15000);
        QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
        // a set from somewhere else (a shell, an agent) moves the branch head; the open app picks it up
        const auto before = store.head();
        QProcess p;
        p.start(QString::fromUtf8(qgetenv("OMAMOBILE_SETTINGS_CLI")), {"set", "test.knob", "on", "--actor", "test"});
        QVERIFY(p.waitForFinished(20000));
        QCOMPARE(p.exitCode(), 0);
        QTRY_VERIFY_WITH_TIMEOUT(store.head() != before, 15000);
        bool on = false;
        for (const auto &v : store.settings()) if (v.toMap().value("id") == "test.knob") on = v.toMap().value("value").toBool();
        QVERIFY(on);
        QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);   // let the chained probe finish before the store goes
    }
    // The sheet lists exactly what `omamobile-profile list` prints (regression profile-list-mismatch, 2026-12-20: the
    // sheet offered a hard-coded lab/carry on a phone whose tool had none).
    void profileListIsTheToolsList() {
        const auto script = [&](const QString &name, const QString &body) {
            const auto path = m_dir.path() + "/" + name;
            QFile f(path);
            if (!f.open(QIODevice::WriteOnly)) return QString();
            f.write(body.toUtf8());
            return path;
        };
        {
            qputenv("OMAMOBILE_PROFILE_TOOL", script("list-two.py", "import sys\nprint('  carry'); print('* lab')\n").toUtf8());
            SettingsStore store;
            QTRY_VERIFY_WITH_TIMEOUT(store.profilesKnown(), 30000);
            QCOMPARE(store.profiles(), (QStringList{"carry", "lab"}));
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
        }
        {
            qputenv("OMAMOBILE_PROFILE_TOOL", script("list-none.py", "import sys\n").toUtf8());
            SettingsStore store;
            QTRY_VERIFY_WITH_TIMEOUT(store.profilesKnown(), 30000);
            QVERIFY(store.profiles().isEmpty());   // never a hard-coded fallback
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
        }
        qputenv("OMAMOBILE_PROFILE_TOOL", "/nonexistent");
    }
    // A risky change that is not kept goes back without a commit, so nothing moves the branch head: the banner has
    // to look again after its deadline (regression settings-revert-banner-stuck, OP7 2026-12-22: "Going back to On..."
    // stayed 10 s to over a minute after Wi-Fi was back on).
    void pendingBannerClearsAfterDeadline() {
        const auto flag = m_dir.path() + "/pending-until";
        const auto wrap = m_dir.path() + "/set-wrap.sh";
        {
            QFile f(wrap);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(QStringLiteral("#!/bin/sh\nif [ \"$1\" = pending ]; then\n  [ -f '%1' ] && [ \"$(date +%s)\" -lt \"$(cat '%1')\" ] && echo 'test.knob on -> off, reverts in 2 s'\n  exit 0\nfi\nexec '%2' \"$@\"\n")
                    .arg(flag, QString::fromUtf8(SOURCE_DIR "/bin/omamobile-set")).toUtf8());
            f.close();
            f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
        }
        {
            QFile f(flag);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(QByteArray::number(QDateTime::currentSecsSinceEpoch() + 3));
        }
        const auto cli = qgetenv("OMAMOBILE_SETTINGS_CLI");
        qputenv("OMAMOBILE_SETTINGS_CLI", wrap.toUtf8());
        {
            SettingsStore store;
            QTRY_VERIFY_WITH_TIMEOUT(!store.pending().isEmpty(), 15000);
            bool on = false;
            for (const auto &v : store.settings()) if (v.toMap().value("id") == "test.knob") on = v.toMap().value("value").toBool();
            QVERIFY(!on);  // while it waits: the new value (the journal has on, from followsProfileAndRepo)
            QTRY_VERIFY_WITH_TIMEOUT(store.pending().isEmpty(), 8000);   // without a commit or a file change
            const auto knobOn = [&store] {
                for (const auto &v : store.settings()) if (v.toMap().value("id") == "test.knob") return v.toMap().value("value").toBool();
                return false;
            };
            QTRY_VERIFY_WITH_TIMEOUT(knobOn(), 5000);   // gone back: the value the phone runs again
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
            for (const auto &v : store.settings()) if (v.toMap().value("id") == "test.knob") on = v.toMap().value("value").toBool();
            QVERIFY(on);   // and after the reload
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
        }
        qputenv("OMAMOBILE_SETTINGS_CLI", cli);
    }
    void switchErrorsArePlainWords() {
        QCOMPARE(SettingsStore::plainSwitchError("omamobile-profile: no profile 'lab' (have: none)\n"),
                 QStringLiteral("This phone has no profile called lab yet. Profiles arrive with the next config sync."));
        QCOMPARE(SettingsStore::plainSwitchError("omamobile-profile: sudo needs a password"),
                 QStringLiteral("Sudo needs a password."));
        QCOMPARE(SettingsStore::plainSwitchError(""), QStringLiteral("The switch failed without saying why."));
    }
};

int main(int argc, char **argv) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QGuiApplication app(argc, argv);
    StoreWatchTests t;
    return QTest::qExec(&t, argc, argv);
}
#include "store_watch_tests.moc"
