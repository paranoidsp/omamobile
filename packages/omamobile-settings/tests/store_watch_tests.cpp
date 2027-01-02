// SPDX-License-Identifier: MIT
// The open app follows changes made elsewhere: a profile switch from the fleet (current.json replaced by rename)
// and a set from a shell (the repo's branch head moves).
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
        // a SECOND commit updates refs/heads/phone/<device> in place (inotify on refs/heads alone misses this!)
        const auto secondBefore = store.head();
        QProcess p2;
        p2.start(QString::fromUtf8(qgetenv("OMAMOBILE_SETTINGS_CLI")), {"set", "test.knob", "off", "--actor", "test"});
        QVERIFY(p2.waitForFinished(20000));
        QCOMPARE(p2.exitCode(), 0);
        QTRY_VERIFY_WITH_TIMEOUT(store.head() != secondBefore, 15000);
        bool on2 = true;
        for (const auto &v : store.settings()) if (v.toMap().value("id") == "test.knob") on2 = v.toMap().value("value").toBool();
        QVERIFY(!on2);
        QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
        // restore "on" so later tests (e.g. pendingBannerClearsAfterDeadline) keep the prior journal state
        const auto thirdBefore = store.head();
        QProcess p3;
        p3.start(QString::fromUtf8(qgetenv("OMAMOBILE_SETTINGS_CLI")), {"set", "test.knob", "on", "--actor", "test"});
        QVERIFY(p3.waitForFinished(20000));
        QCOMPARE(p3.exitCode(), 0);
        QTRY_VERIFY_WITH_TIMEOUT(store.head() != thirdBefore, 15000);
        bool on3 = false;
        for (const auto &v : store.settings()) if (v.toMap().value("id") == "test.knob") on3 = v.toMap().value("value").toBool();
        QVERIFY(on3);
        QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
    }
    // The sheet lists exactly what `omamobile-profile list` prints (2026-12-20: the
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
            qputenv("OMAMOBILE_PROFILE_TOOL", script("list-two.py", "import sys\nimport json\nif sys.argv[1] == 'list':\n    print('  carry'); print('* lab')\nelif sys.argv[2] == 'lab':\n    print(json.dumps({'title': 'Bench', 'summary': 'Words of its own'}))\nelse:\n    sys.exit(1)\n").toUtf8());
            SettingsStore store;
            QTRY_VERIFY_WITH_TIMEOUT(store.profilesKnown(), 30000);
            QCOMPARE(store.profiles(), (QStringList{"carry", "lab"}));
            QTRY_COMPARE_WITH_TIMEOUT(store.profileTexts().value("lab").toMap().value("title").toString(), QStringLiteral("Bench"), 30000);
            QCOMPARE(store.profileTexts().value("lab").toMap().value("summary").toString(), QStringLiteral("Words of its own"));
            QVERIFY(!store.profileTexts().contains("carry"));   // none of its own: the page shows the name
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
    // Coming back to the window (from the quick settings, another app, the lock screen) reads the page on screen and
    // nothing else. It used to start every reader again, history and profiles included, on each return: most of the
    // 2 min 55 s of processor time the app took in half an hour on a phone (settings-return-rereads).
    void returningReadsOnlyThePage() {
        const auto calls = m_dir.path() + "/calls", wrap = m_dir.path() + "/set-count.sh";
        QFile f(wrap);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(QStringLiteral("#!/bin/sh\necho \"$1\" >>'%1'\nexec '%2' \"$@\"\n").arg(calls, QString::fromUtf8(SOURCE_DIR "/bin/omamobile-set")).toUtf8());
        f.close();
        f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
        const auto cli = qgetenv("OMAMOBILE_SETTINGS_CLI");
        const auto seen = [&calls] { QFile c(calls); return c.open(QIODevice::ReadOnly) ? QString::fromUtf8(c.readAll()).split('\n', Qt::SkipEmptyParts) : QStringList(); };
        const auto awayAndBack = [] { emit qApp->applicationStateChanged(Qt::ApplicationInactive); emit qApp->applicationStateChanged(Qt::ApplicationActive); };
        qputenv("OMAMOBILE_SETTINGS_CLI", wrap.toUtf8());
        {
            SettingsStore store;
            QTRY_VERIFY_WITH_TIMEOUT(store.ready() && !store.busy(), 20000);
            QTRY_VERIFY_WITH_TIMEOUT(seen().contains("history"), 5000);
            QFile::remove(calls);
            awayAndBack();
            QVERIFY(store.busy());
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
            QCOMPARE(seen(), QStringList{"build"});
            // a change waiting to be kept shows its banner on the way back, though the journal's head did not move
            QFile::remove(calls);
            QDir().mkpath(m_dir.path() + "/state/pending");
            QFile w(m_dir.path() + "/state/pending/x.json");
            QVERIFY(w.open(QIODevice::WriteOnly));
            w.write("{}"); w.close();
            awayAndBack();
            QTRY_VERIFY_WITH_TIMEOUT(seen().contains("pending"), 20000);
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
            QVERIFY(!seen().contains("history"));
            w.remove();
        }
        qputenv("OMAMOBILE_SETTINGS_CLI", cli);
        QFile::remove(m_dir.path() + "/state/app-cache.json");
    }
    // What was switched elsewhere while the window was away is right after the return. Until it is read the old value
    // stands as it was, without a busy sign; a command that takes long makes only its own row unknown.
    void returningShowsWhatChangedOutside() {
        const auto d = m_dir.path() + "/outside";
        QDir().mkpath(d + "/schema");
        const auto write = [](const QString &path, const QByteArray &text) { QFile f(path); return f.open(QIODevice::WriteOnly) && f.write(text) == text.size(); };
        QVERIFY(write(d + "/wifi", "on\n") && write(d + "/wait", "0\n"));
        const auto q = [&d](const char *n) { return ("\"" + d + "/" + n + "\"").toUtf8(); };
        QVERIFY(write(d + "/schema/10.toml", "[\"net.wifi\"]\ntype = \"bool\"\npage = \"Connectivity\"\nglance = true\nenforce = false\ndefault = false\nset = [\"true\"]\n"
            "get = [\"sh\", \"-c\", \"sleep $(cat $1); cat $0\", " + q("wifi") + ", " + q("wait") + "]\n"
            "[\"net.other\"]\ntype = \"int\"\npage = \"Connectivity\"\nglance = true\ndefault = 1\nset = [\"true\"]\nget = [\"echo\", \"7\"]\n"));
        const auto schema = qgetenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS");
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", (d + "/schema").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", (d + "/schema").toUtf8());
        QFile::remove(m_dir.path() + "/state/app-cache.json");
        {
            SettingsStore store;
            QTRY_VERIFY_WITH_TIMEOUT(store.ready() && !store.busy(), 20000);
            QCOMPARE(row(store, "net.wifi").value("value").toBool(), true);
            QVERIFY(write(d + "/wifi", "off\n") && write(d + "/wait", "2\n"));
            emit qApp->applicationStateChanged(Qt::ApplicationInactive);
            emit qApp->applicationStateChanged(Qt::ApplicationActive);
            QVERIFY(store.busy() && store.quiet());
            QVERIFY(row(store, "net.wifi").value("value").toBool() && !row(store, "net.wifi").value("checking").toBool());
            QTRY_VERIFY_WITH_TIMEOUT(row(store, "net.wifi").value("checking").toBool(), 1900);
            QVERIFY(!store.quiet());
            QVERIFY(!row(store, "net.other").value("checking").toBool());
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
            QCOMPARE(row(store, "net.wifi").value("value").toBool(), false);
            QVERIFY(!row(store, "net.wifi").value("checking").toBool());
        }
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", schema);
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", schema);
        QFile::remove(m_dir.path() + "/state/app-cache.json");
    }
    // The reader itself starts slowly and then a command hangs: the old value must not stand as known until the hung
    // command's limit is over (it did for 9.5 s: the quiet second ended before anything was asked).
    void returningWithASlowReader() {
        const auto d = m_dir.path() + "/slowreader";
        QDir().mkpath(d + "/schema");
        const auto write = [](const QString &path, const QByteArray &text) { QFile f(path); return f.open(QIODevice::WriteOnly) && f.write(text) == text.size(); };
        QVERIFY(write(d + "/wait", "0\n") && write(d + "/start", "0\n"));
        QVERIFY(write(d + "/set.sh", QStringLiteral("#!/bin/sh\nsleep $(cat '%1/start')\nexec '%2' \"$@\"\n").arg(d, QString::fromUtf8(SOURCE_DIR "/bin/omamobile-set")).toUtf8()));
        QVERIFY(QFile::setPermissions(d + "/set.sh", QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        QVERIFY(write(d + "/schema/10.toml", ("[\"net.wifi\"]\ntype = \"bool\"\npage = \"Connectivity\"\nglance = true\nenforce = false\ndefault = false\nset = [\"true\"]\n"
            "get = [\"sh\", \"-c\", \"sleep $(cat $0); echo on\", \"" + d + "/wait\"]\n").toUtf8()));
        const auto schema = qgetenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS"), cli = qgetenv("OMAMOBILE_SETTINGS_CLI");
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", (d + "/schema").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", (d + "/schema").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_CLI", (d + "/set.sh").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_PROBE_S", "6");
        QFile::remove(m_dir.path() + "/state/app-cache.json");
        {
            SettingsStore store;
            QTRY_VERIFY_WITH_TIMEOUT(store.ready() && !store.busy(), 20000);
            QVERIFY(row(store, "net.wifi").value("value").toBool() && !row(store, "net.wifi").value("checking").toBool());
            QVERIFY(write(d + "/wait", "60\n") && write(d + "/start", "1.3\n"));
            emit qApp->applicationStateChanged(Qt::ApplicationInactive);
            emit qApp->applicationStateChanged(Qt::ApplicationActive);
            QVERIFY(!row(store, "net.wifi").value("checking").toBool());
            QTRY_VERIFY_WITH_TIMEOUT(row(store, "net.wifi").value("checking").toBool(), 4000);
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
            QVERIFY(row(store, "net.wifi").value("unread").toBool());
        }
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", schema);
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", schema);
        qputenv("OMAMOBILE_SETTINGS_CLI", cli);
        qunsetenv("OMAMOBILE_SETTINGS_PROBE_S");
        QFile::remove(m_dir.path() + "/state/app-cache.json");
    }
    // A risky change that is not kept goes back without a commit, so nothing moves the branch head: the banner has
    // to look again after its deadline (OP7 2026-12-22: "Going back to On..."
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
    // A slider's level follows the finger while a save hangs: the previews don't wait for it, and ten quick moves
    // don't queue ten runs, only the newest value is run after the one under way.
    void aHungSaveDoesNotHoldTheSlider() {
        const auto d = m_dir.path() + "/slider";
        QDir().mkpath(d + "/schema");
        const auto write = [](const QString &path, const QByteArray &text) { QFile f(path); return f.open(QIODevice::WriteOnly) && f.write(text) == text.size(); };
        QVERIFY(write(d + "/cli.sh", QStringLiteral("#!/bin/sh\n[ \"$1\" != set ] || exec sleep 30\nexec '%1' \"$@\"\n").arg(QString::fromUtf8(SOURCE_DIR "/bin/omamobile-set")).toUtf8()));
        QVERIFY(write(d + "/apply.sh", QStringLiteral("#!/bin/sh\nsleep 0.05\necho \"$1\" >>'%1/levels'\n").arg(d).toUtf8()));
        for (const auto &f : {d + "/cli.sh", d + "/apply.sh"}) QVERIFY(QFile::setPermissions(f, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        QVERIFY(write(d + "/schema/10.toml", ("[\"sound.level\"]\ntype = \"int\"\npage = \"Sound & Haptics\"\nmin = 0\nmax = 100\nstep = 5\nenforce = false\napply = \"live\"\ndefault = 30\n"
            "set = [\"" + d + "/apply.sh\", \"{value}\"]\nget = [\"echo\", \"30\"]\n").toUtf8()));
        const auto schema = qgetenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS"), cli = qgetenv("OMAMOBILE_SETTINGS_CLI");
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", (d + "/schema").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", (d + "/schema").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_CLI", (d + "/cli.sh").toUtf8());
        QFile::remove(m_dir.path() + "/state/app-cache.json");
        {
            SettingsStore store;
            store.begin("category:Sound & Haptics");
            QTRY_VERIFY_WITH_TIMEOUT(store.ready(), 20000);
            QTRY_VERIFY_WITH_TIMEOUT(!row(store, "sound.level").value("checking").toBool(), 8000);
            QCOMPARE(row(store, "sound.level").value("step").toInt(), 1);   // a percentage goes by ones
            store.set("sound.level", 31);                                   // hangs for 30 s
            for (int v = 41; v <= 50; ++v) store.preview("sound.level", v);
            const auto levels = [&d] { QFile f(d + "/levels"); return f.open(QIODevice::ReadOnly) ? f.readAll().trimmed().split('\n') : QList<QByteArray>(); };
            QTRY_VERIFY_WITH_TIMEOUT(!levels().isEmpty() && levels().last() == "50", 3000);
            QVERIFY(levels().size() <= 3);
            QVERIFY(row(store, "sound.level").value("saving").toBool());   // the save is still under way
        }
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", schema);
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", schema);
        qputenv("OMAMOBILE_SETTINGS_CLI", cli);
        QFile::remove(m_dir.path() + "/state/app-cache.json");
    }
    // The words as typed come before the single words found here and there (settings-search-order). The fixture's
    // rows stand in the order of their ids, and the ones that only hold the single words come first in it.
    void searchPutsTheTypedWordsFirst() {
        const auto d = m_dir.path() + "/search";
        QDir().mkpath(d + "/schema");
        QFile f(d + "/schema/10.toml");
        QVERIFY(f.open(QIODevice::WriteOnly));
        int order = 0;
        const auto knob = [&](const char *id, const char *title, const char *summary, const char *more = "") {
            f.write(QStringLiteral("[\"%1\"]\ntitle = \"%2\"\nsummary = \"%3\"\npage = \"System\"\norder = %5\ntype = \"bool\"\ndefault = false\n%4")
                    .arg(id, title, summary, more).arg(++order).toUtf8());
        };
        knob("a.media", "Media volume", "All sounds in one place.");
        knob("b.font", "Terminal font size", "For all terminals, in one step.");
        knob("c.buzz", "Vibrate on ring", "A key or a button press rings.");
        knob("d.symbols", "Hold a key for its symbol after", "How long a key press lasts.");
        knob("e.words", "Press to show a key", "");
        knob("f.signs", "Wi-Fi, mobile and battery", "One sign for all of them in the bar.", "labels = { all = \"all in one\" }\n");
        knob("g.short", "Buzz strength", "The press of a key.", "short = \"key press\"\n");
        knob("h.size", "All in one: size", "How large the sign is.");
        knob("i.strength", "Key press strength", "");
        knob("j.vibrate", "Vibrate on key press", "");
        f.close();
        const auto schema = qgetenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS");
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", (d + "/schema").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", (d + "/schema").toUtf8());
        QFile::remove(m_dir.path() + "/state/app-cache.json");
        {
            SettingsStore store;
            QTRY_VERIFY_WITH_TIMEOUT(store.ready() && !store.busy(), 20000);
            const auto found = [&store](const char *q) {
                QStringList ids;
                for (const auto &v : store.search(q)) ids << v.toMap().value("id").toString();
                return ids;
            };
            QCOMPARE(found("all in one"), (QStringList{"h.size", "f.signs", "a.media", "b.font"}));
            QCOMPARE(found("  Key  press "), (QStringList{"i.strength", "j.vibrate", "g.short", "e.words", "d.symbols", "c.buzz"}));
            QVERIFY(found("").isEmpty());
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
        }
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", schema);
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", schema);
        QFile::remove(m_dir.path() + "/state/app-cache.json");
    }
    // Regression settings-slow-start: the rows of the last run are there at once but never pass for the phone's state;
    // each value counts when its own probe has answered; a hung probe costs its own row only.
    static QVariantMap row(const SettingsStore &store, const QString &id) { return store.setting(id); }
    void slowProbesDoNotHoldThePage() {
        const auto d = m_dir.path();
        QDir().mkpath(d + "/slow");
        const auto script = d + "/probe.sh";
        const auto write = [](const QString &path, const QByteArray &text) {
            QFile f(path);
            if (!f.open(QIODevice::WriteOnly)) return false;
            f.write(text);
            f.close();
            return f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
        };
        QVERIFY(write(d + "/wifi", "on\n"));
        QVERIFY(write(d + "/slow-s", "0\n"));
        QVERIFY(write(script, ("#!/bin/sh\ncase $1 in\nset) echo \"$2\" >'" + d + "/wifi'; echo \"$2\" >>'" + d + "/sets' ;;\n"
            "wifi) sleep $(cat '" + d + "/slow-s'); cat '" + d + "/wifi' ;;\nhang) exec sleep 600 ;;\nquick) echo 7 ;;\nesac\n").toUtf8()));
        const auto p = script.toUtf8();
        QVERIFY(write(d + "/slow/10.toml",
            "[\"net.wifi\"]\ntype = \"bool\"\npage = \"Connectivity\"\nglance = true\nenforce = false\ndefault = false\nset = [\"" + p + "\", \"set\", \"{value}\"]\nget = [\"" + p + "\", \"wifi\"]\n"
            "[\"net.hung\"]\ntype = \"bool\"\npage = \"Connectivity\"\ndefault = true\nset = [\"true\"]\nget = [\"" + p + "\", \"hang\"]\n"
            "[\"net.quick\"]\ntype = \"int\"\npage = \"Connectivity\"\ndefault = 1\nset = [\"true\"]\nget = [\"" + p + "\", \"quick\"]\n"));
        const auto schema = qgetenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS");
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", (d + "/slow").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", (d + "/slow").toUtf8());
        qputenv("OMAMOBILE_SETTINGS_PROBE_S", "3");
        QFile::remove(d + "/state/app-cache.json");
        {
            SettingsStore store;
            store.begin("category:Connectivity");
            QVERIFY(!store.ready());   // first start: nothing to show yet
            QTRY_VERIFY_WITH_TIMEOUT(store.ready(), 10000);
            QVERIFY(row(store, "net.hung").value("checking").toBool());
            QVERIFY(row(store, "net.hung").value("value").isNull());   // no value yet: not its default (on)
            QTRY_VERIFY_WITH_TIMEOUT(!row(store, "net.quick").value("checking").toBool() && !row(store, "net.wifi").value("checking").toBool(), 2500);
            QCOMPARE(row(store, "net.quick").value("value").toInt(), 7);
            QCOMPARE(row(store, "net.wifi").value("value").toBool(), true);
            QVERIFY(row(store, "net.hung").value("checking").toBool());   // the others did not wait for it
            store.set("net.hung", false);
            QVERIFY(!row(store, "net.hung").value("saving").toBool());    // no tap before its state is known
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 15000);
            QVERIFY(row(store, "net.hung").value("unread").toBool() && !row(store, "net.hung").value("checking").toBool());
            QVERIFY(row(store, "net.hung").value("value").isNull());
            store.set("net.hung", false);
            QVERIFY(!row(store, "net.hung").value("saving").toBool());    // nor when it could not be read
        }
        // the next start: Wi-Fi went off meanwhile, and its probe takes a second
        QVERIFY(write(d + "/wifi", "off\n"));
        QVERIFY(write(d + "/slow-s", "1\n"));
        {
            SettingsStore store;
            QVERIFY(store.ready() && !store.loading());   // the last run's rows, before anything has run
            QVERIFY(row(store, "net.wifi").value("checking").toBool() && row(store, "net.wifi").value("value").toBool());
            QVERIFY(store.category("Connectivity").value("checking").toBool());
            store.set("net.wifi", false);   // a tap on the old On
            QVERIFY(!row(store, "net.wifi").value("saving").toBool());
            QVERIFY(!QFileInfo::exists(d + "/sets"));
            QTRY_VERIFY_WITH_TIMEOUT(!row(store, "net.wifi").value("checking").toBool(), 10000);
            QCOMPARE(row(store, "net.wifi").value("value").toBool(), false);
            QVERIFY(row(store, "net.quick").value("checking").toBool());   // not on the home page: not read, not known
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 15000);
            QVERIFY(!store.checking());
            // known now: a tap works, shows at once, and stays through the refresh after it
            store.set("net.wifi", true);
            QVERIFY(row(store, "net.wifi").value("saving").toBool() && row(store, "net.wifi").value("value").toBool());
            QTRY_VERIFY_WITH_TIMEOUT(!row(store, "net.wifi").value("saving").toBool(), 10000);
            QCOMPARE(row(store, "net.wifi").value("value").toBool(), true);
            QVERIFY(!row(store, "net.wifi").value("checking").toBool());
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 15000);
            QCOMPARE(row(store, "net.wifi").value("value").toBool(), true);
            // opening the page reads the rest of it
            store.show("category:Connectivity");
            QTRY_VERIFY_WITH_TIMEOUT(!row(store, "net.quick").value("checking").toBool(), 10000);
            QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 15000);
        }
        qputenv("OMAMOBILE_SETTINGS_SCHEMA_DIRS", schema);
        qputenv("OMAMOBILE_SETTINGS_TRUST_DIRS", schema);
        qunsetenv("OMAMOBILE_SETTINGS_PROBE_S");
        QFile::remove(d + "/state/app-cache.json");
    }
    // No omamobile-set on this phone, or one that dies: the app has to hear that loading is over (the classic pages)
    void noCliEndsTheLoadingState() {
        for (const auto &program : {QStringLiteral("/nonexistent/omamobile-set"), QStringLiteral("/bin/false")}) {
            SettingsStore store;
            store.setProgram(program);
            bool told = false;
            connect(&store, &SettingsStore::changed, this, [&] { told = told || !store.loading(); });
            QTRY_VERIFY_WITH_TIMEOUT(told, 5000);
            QVERIFY(!store.ready());
        }
    }
    // Change password: both passwords reach the helper on its stdin, whole, and never as an argument.
    void passwordGoesOnStdinOnly() {
        const auto cli = m_dir.path() + "/password", seen = m_dir.path() + "/seen";
        QFile f(cli);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(QStringLiteral("#!/bin/sh\nprintf '%s|' \"$@\" >'%1'\ntr '\\0' '|' >>'%1'\necho '{\"ok\": true, \"letters\": true}'\n").arg(seen).toUtf8());
        f.close();
        QVERIFY(f.setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("OMAMOBILE_PASSWORD_CLI", cli.toUtf8());
        qputenv("OMAMOBILE_PASSWORD_SOCK", "/nonexistent");
        { SettingsStore none; QVERIFY(!none.passwordChangeable()); }
        qputenv("OMAMOBILE_PASSWORD_SOCK", cli.toUtf8());
        SettingsStore store;
        QVERIFY(store.passwordChangeable());
        QSignalSpy done(&store, &SettingsStore::passwordDone);
        store.changePassword(QStringLiteral("old one"), QStringLiteral("n\u00e9w $x"));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, 15000);
        QCOMPARE(done[0][0].toMap().value("ok").toBool(), true);
        QFile s(seen);
        QVERIFY(s.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(s.readAll()), QStringLiteral("change|old one|n\u00e9w $x|"));
        store.changePassword(QStringLiteral("a"), QString(QChar(0)));
        QCOMPARE(done.count(), 2);
        QCOMPARE(done[1][0].toMap().value("ok").toBool(), false);
        QTRY_VERIFY_WITH_TIMEOUT(!store.busy(), 20000);
    }
    // The app is closed while a change is being saved, and with a newer one still waiting: both go through, in order.
    void closingLetsAChangeFinish() {
        const auto d = m_dir.path(), log = d + "/close.log", cli = d + "/slow-set";
        const auto real = qgetenv("OMAMOBILE_SETTINGS_CLI");
        QFile f(cli);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(QStringLiteral("#!/bin/bash\nif [ \"$1\" = set ]; then\n  echo \"start $3\" >>'%1'; sleep 1; echo early || exit 1; echo word >&2 || exit 1; sleep 1; echo \"done $3\" >>'%1'\nfi\nexec '%2' \"$@\"\n")
                    .arg(log, QString::fromUtf8(real)).toUtf8());
        f.close();
        QVERIFY(f.setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        const auto lines = [&log] { QFile l(log); return l.open(QIODevice::ReadOnly) ? QString::fromUtf8(l.readAll()).split('\n', Qt::SkipEmptyParts) : QStringList(); };
        const auto stored = [&] {
            QProcess p;
            p.start(QString::fromUtf8(real), {"get", "test.knob"});
            p.waitForFinished(20000);
            return QString::fromUtf8(p.readAllStandardOutput()).trimmed();
        };
        const auto names = QDir(QDir::tempPath()).entryList({"settings-store-watch-tests.*"}).size();
        qputenv("OMAMOBILE_SETTINGS_CLI", cli.toUtf8());
        {
            SettingsStore store;
            QTRY_VERIFY_WITH_TIMEOUT(store.ready() && !store.busy(), 20000);
            store.set("test.knob", false);
            QTRY_COMPARE_WITH_TIMEOUT(lines(), QStringList{"start off"}, 10000);
            QVERIFY(QMetaObject::invokeMethod(qApp, "aboutToQuit"));
            store.set("test.knob", true);
        }
        qputenv("OMAMOBILE_SETTINGS_CLI", real);
        QCOMPARE(lines(), QStringList{"start off"});   // closing doesn't wait for it
        QTRY_COMPARE_WITH_TIMEOUT(lines(), (QStringList{"start off", "done off", "start on", "done on"}), 15000);
        QTRY_COMPARE_WITH_TIMEOUT(stored(), QStringLiteral("on"), 15000);
        QCOMPARE(QDir(QDir::tempPath()).entryList({"settings-store-watch-tests.*"}).size(), names);   // nothing left lying about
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
