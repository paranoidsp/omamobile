// SPDX-License-Identifier: MIT
#pragma once
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QProcess>
#include <QVariantList>
#include <QVariantMap>
#include <QStringList>
#include <functional>

// The journaled settings (omamobile-set): the schema-driven pages read the merged build cache through this, and
// every change goes through the CLI with --actor ui, never by writing files. Ready only when the CLI is present
// and answered a build with at least one setting; otherwise the app keeps its classic pages.
class SettingsStore : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    // true until the first build has answered (or 15 s passed): the app shows a loading state, not the classic page
    Q_PROPERTY(bool loading READ loading NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QVariantList settings READ settings NOTIFY changed)
    Q_PROPERTY(QVariantList categories READ categories NOTIFY changed)
    Q_PROPERTY(QVariantList history READ history NOTIFY historyChanged)
    Q_PROPERTY(QVariantList pending READ pending NOTIFY changed)
    Q_PROPERTY(QString phone READ phone NOTIFY changed)
    Q_PROPERTY(QString profile READ profile NOTIFY changed)
    Q_PROPERTY(QString head READ head NOTIFY changed)
    Q_PROPERTY(int changedCount READ changedCount NOTIFY changed)
    Q_PROPERTY(QString message READ message NOTIFY messageChanged)
    Q_PROPERTY(bool messageIsError READ messageIsError NOTIFY messageChanged)
    // the lock's pattern (omamobile-omarchy 0053): `omamobile-pattern state` = ready | unset | wait N | password REASON,
    // "" when the helper is not installed. Enrolment pipes the digits to `pkexec omamobile-pattern set --user` on stdin.
    Q_PROPERTY(QString patternState READ patternState NOTIFY changed)
    Q_PROPERTY(QString version READ version CONSTANT)
    Q_PROPERTY(QString switchingTo READ switchingTo NOTIFY changed)
    Q_PROPERTY(QStringList profiles READ profiles NOTIFY changed)
    Q_PROPERTY(bool profilesKnown READ profilesKnown NOTIFY changed)
    Q_PROPERTY(QString shotFile READ shotFile CONSTANT)
    Q_PROPERTY(QString shotRoute READ shotRoute CONSTANT)
public:
    explicit SettingsStore(QObject *parent = nullptr);
    bool ready() const { return m_ready; }
    bool loading() const { return m_loading; }
    bool busy() const { return m_busy > 0; }
    QVariantList settings() const { return m_settings; }
    QVariantList categories() const { return m_categories; }
    QVariantList history() const { return m_history; }
    QVariantList pending() const { return m_pending; }
    QString phone() const { return m_phone; }
    QString profile() const { return m_profile; }
    QString head() const { return m_head; }
    int changedCount() const { return m_changedCount; }
    QString message() const { return m_message; }
    bool messageIsError() const { return m_messageIsError; }
    QString patternState() const { return m_patternState; }
    QString shotFile() const { return m_shotFile; }
    QString version() const;
    QString switchingTo() const { return m_switchingTo; }
    QStringList profiles() const { return m_profiles; }
    bool profilesKnown() const { return m_profilesKnown; }   // `omamobile-profile list` has answered
    QString shotRoute() const { return m_shotRoute; }

    Q_INVOKABLE void reload();
    Q_INVOKABLE QVariantMap setting(const QString &id) const;
    Q_INVOKABLE QVariantMap category(const QString &name) const;
    Q_INVOKABLE QVariantList settingsIn(const QString &category) const;
    Q_INVOKABLE QVariantList search(const QString &query) const;
    Q_INVOKABLE QVariantList historyOf(const QString &id) const;
    Q_INVOKABLE QString display(const QVariant &value, const QString &id) const;
    Q_INVOKABLE QString when(const QString &iso) const;
    Q_INVOKABLE void set(const QString &id, const QVariant &value);
    Q_INVOKABLE void reset(const QString &id);
    Q_INVOKABLE void undo(const QString &id);
    Q_INVOKABLE void revert(const QString &commit);
    Q_INVOKABLE void rollbackTo(const QString &commit);
    Q_INVOKABLE void confirm(const QString &id);
    Q_INVOKABLE void clearMessage() { say({}, false); }
    Q_INVOKABLE void setPattern(const QString &digits);
    Q_INVOKABLE void switchProfile(const QString &name);
    static QString plainSwitchError(const QString &stderrText);
    void setProgram(const QString &program) { m_program = program; }
signals:
    void changed();
    void busyChanged();
    void historyChanged();
    void messageChanged();
    void patternSaved(bool ok, const QString &why);
private:
    void run(const QStringList &args, std::function<void(int, const QByteArray &, const QByteArray &)> done,
             const QString &program = {}, const QByteArray &input = {}, int timeoutMs = 60000);
    void refresh(bool probe);
    void fetchPending();
    void change(const QStringList &args, const QString &okText);
    void loadBuild(const QByteArray &json, bool quick = false);
    void rebuildCategories();
    void say(const QString &text, bool error);
    QString m_program, m_patternCli, m_pkexec, m_patternState, m_profileTool, m_switchingTo;
    QStringList m_profiles;
    bool m_profilesKnown = false;
    QString m_justSet;
    bool m_ready = false;
    bool m_loading = true;
    int m_busy = 0, m_changedCount = 0;
    QVariantList m_settings, m_categories, m_history, m_pending;
    QString m_phone, m_profile, m_head, m_message, m_shotFile, m_shotRoute;
    bool m_messageIsError = false;
    // someone else changed the profile or the settings repo (fleet push, omamobile-set from a shell, an agent):
    // reload instead of showing the old world until the app is relaunched
    QFileSystemWatcher m_watch;
    QTimer m_outside;
    QStringList m_watchFiles, m_watchDirs;
    bool m_wasInactive = false;
    // a risky change that was not kept goes back without a commit (nothing for the watcher to see): look again
    // after its deadline, then once a second until it is gone, and reload the values (settings-revert-banner-stuck)
    QTimer m_pendingPoll;
    int m_pendingPolls = 0;
    void rewatch();
};
