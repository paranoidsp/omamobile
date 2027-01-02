// SPDX-License-Identifier: MIT
#pragma once
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QProcess>
#include <QVariantList>
#include <QVariantMap>
#include <QSet>
#include <QStringList>
#include <functional>

// The journaled settings (omamobile-set): the schema-driven pages read the merged build cache through this, and
// every change goes through the CLI with --actor ui, never by writing files. Ready only when the CLI is present
// and answered a build with at least one setting; otherwise the app keeps its classic pages.
// Reads are `omamobile-set build --stream`: the journal's values at once, then the live value of each setting on the
// page being shown, as its backend answers. The rows of the last run are kept in a cache file, so the first frame
// already has them.
void settingsTiming(const char *what);

class SettingsStore : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    // true until there are rows to draw (the last run's, or the first build's; or 15 s passed): the app shows a
    // loading state, not the classic page
    Q_PROPERTY(bool loading READ loading NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    // changes that are applied and wait for their common commit: 0 none, 1 waiting (saveTurn goes up when the seconds
    // start again), 2 just saved
    Q_PROPERTY(int saveState READ saveState NOTIFY saveStateChanged)
    Q_PROPERTY(int saveTurn READ saveTurn NOTIFY saveStateChanged)
    Q_PROPERTY(int saveDelay READ saveDelay CONSTANT)
    Q_PROPERTY(bool quiet READ quiet NOTIFY busyChanged)   // busy with a look on return: no busy sign for that
    // some of the shown page's values are not known to be the phone's current ones yet (their rows say `checking`)
    Q_PROPERTY(bool checking READ checking NOTIFY changed)
    // counts the changes: a QML binding that calls setting(id) reads this to be run again
    Q_PROPERTY(int revision READ revision NOTIFY changed)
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
    // changePassword: omamobile-password sets it through a root service that checks it and can go back; both passwords
    // on its stdin, never an argument or a log line.
    // "" when the helper is not installed. Enrolment pipes the digits to `pkexec omamobile-pattern set --user` on stdin.
    Q_PROPERTY(bool passwordChangeable READ passwordChangeable NOTIFY changed)
    Q_PROPERTY(bool historyDeletable READ historyDeletable NOTIFY changed)
    Q_PROPERTY(bool keyboardWords READ keyboardWords NOTIFY changed)
    Q_PROPERTY(QVariantList keyboardChanges READ keyboardChanges NOTIFY changed)
    Q_PROPERTY(QString keyboardVersion READ keyboardVersion NOTIFY changed)
    Q_PROPERTY(QString patternState READ patternState NOTIFY changed)
    Q_PROPERTY(QString version READ version CONSTANT)
    Q_PROPERTY(QString switchingTo READ switchingTo NOTIFY changed)
    Q_PROPERTY(QStringList profiles READ profiles NOTIFY changed)
    Q_PROPERTY(QVariantMap profileTexts READ profileTexts NOTIFY changed)
    Q_PROPERTY(bool profilesKnown READ profilesKnown NOTIFY changed)
    Q_PROPERTY(QString shotFile READ shotFile CONSTANT)
    Q_PROPERTY(QString shotRoute READ shotRoute CONSTANT)
public:
    explicit SettingsStore(QObject *parent = nullptr);
    ~SettingsStore() override;
    bool ready() const { return m_ready; }
    bool loading() const { return m_loading; }
    bool busy() const { return m_busy > 0; }
    bool quiet() const { return m_quiet; }
    int saveState() const { return m_saveState; }
    int saveTurn() const { return m_saveTurn; }
    int saveDelay() const { return m_saveTimer.interval(); }
    bool checking() const { return m_checking; }
    int revision() const { return m_revision; }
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
    bool passwordChangeable() const;
    bool historyDeletable() const;
    bool keyboardWords() const;
    QVariantList keyboardChanges() const;
    QString keyboardVersion() const;
    QString patternState() const { return m_patternState; }
    QString shotFile() const { return m_shotFile; }
    QString version() const;
    QString switchingTo() const { return m_switchingTo; }
    QStringList profiles() const { return m_profiles; }
    QVariantMap profileTexts() const { return m_profileTexts; }   // name -> {title, summary}, as the profile says them
    bool profilesKnown() const { return m_profilesKnown; }   // `omamobile-profile list` has answered
    QString shotRoute() const { return m_shotRoute; }

    Q_INVOKABLE void reload();
    // What is on screen, and so what gets probed: "home" (the values its categories show), "category:NAME", "id:ID"
    // (one setting, with its choices) or "all" (search, Advanced). "" = nothing that needs the phone's state.
    Q_INVOKABLE void show(const QString &scope);
    // Starts reading, for the page the app opens on, before the QML is loaded: the two take the same time side by side.
    // Without it the store starts by itself once the event loop runs.
    void begin(const QString &scope) { m_scope = scope; if (!m_begun) reload(); }
    Q_INVOKABLE QVariantMap setting(const QString &id) const;
    Q_INVOKABLE QVariantMap category(const QString &name) const;
    Q_INVOKABLE QVariantList settingsIn(const QString &category) const;
    Q_INVOKABLE QVariantList search(const QString &query) const;
    Q_INVOKABLE QVariantList historyOf(const QString &id) const;
    Q_INVOKABLE QString display(const QVariant &value, const QString &id) const;
    Q_INVOKABLE QString when(const QString &iso) const;
    Q_INVOKABLE void set(const QString &id, const QVariant &value);
    // Applies a slider's value at once, without saving it: set() does that when the finger is done. One runs at a
    // time and the newest value wins, so a drag never queues up and never waits for a save.
    Q_INVOKABLE void preview(const QString &id, const QVariant &value);
    Q_INVOKABLE void reset(const QString &id);
    Q_INVOKABLE void undo(const QString &id);
    Q_INVOKABLE void revert(const QString &commit, const QString &id = {});   // id: only this setting of the commit
    Q_INVOKABLE void rollbackTo(const QString &commit);
    Q_INVOKABLE void confirm(const QString &id);
    Q_INVOKABLE void clearMessage() { say({}, false); }
    Q_INVOKABLE void setPattern(const QString &digits);
    Q_INVOKABLE void changePassword(const QString &current, const QString &next);
    Q_INVOKABLE void deleteHistory();
    Q_INVOKABLE void switchProfile(const QString &name);
    static QString plainSwitchError(const QString &stderrText);
    void setProgram(const QString &program) { m_program = program; }
signals:
    void changed();
    void busyChanged();
    void saveStateChanged();
    void historyChanged();
    void messageChanged();
    void patternSaved(bool ok, const QString &why);
    void historyDeleted(bool ok, const QString &why);
    void passwordDone(const QVariantMap &result);   // omamobile-password's JSON: ok, changed, error, ...
private:
    void run(const QStringList &args, std::function<void(int, const QByteArray &, const QByteArray &)> done,
             const QString &program = {}, const QByteArray &input = {}, int timeoutMs = 60000);
    void refresh();
    void startStream();
    void stopStream();
    void readStream();
    void streamEnded();
    void afterBuild();
    void fetchPending();
    void fetchPattern();
    void changedNow();
    bool derive();
    void loadCache();
    void saveCache() const;
    // One change at a time and in the order of the taps: two at once would reach the phone in either order. Of several
    // waiting values for one setting only the newest is set.
    struct Change { QStringList args; QString okText; };
    QList<Change> m_changes;    // the first one is running
    bool m_changing = false;
    void change(const QStringList &args, const QString &okText);
    void nextChange();
    bool willSet(const QString &id) const;
    void setSaveState(int state);
    void save();
    QTimer m_saveTimer;         // from the last change to the commit
    int m_saveState = 0, m_saveTurn = 0, m_unsaved = 0;
    void loadBuild(const QJsonObject &doc);
    void loadLive(const QJsonObject &line);
    void rebuildCategories();
    void say(const QString &text, bool error);
    QString m_program, m_patternCli, m_passwordCli, m_passwordSock, m_pkexec, m_rootAction, m_rootActions, m_patternState, m_profileTool, m_switchingTo;
    QStringList m_profiles;
    QVariantMap m_profileTexts;
    bool m_profilesKnown = false;
    QSet<QString> m_justSet;    // ids set by us whose live value has not been read since
    QProcess *m_preview = nullptr;
    QStringList m_previewNext;
    void runPreview(const QStringList &argv);
    // m_all: every row as the build gave it, plus what the probes said (available, live, choices). m_settings is what
    // the app draws, made from it by derive(). A row's value is the phone's own only once its probe has answered:
    // until then the row is `checking` (it shows the last value seen, faded, and takes no tap), and if the probe
    // fails it is `unread`.
    QVariantList m_all;
    QSet<QString> m_verified, m_unread, m_asked;   // ids: answered; asked and failed; asked by the running stream
    QVariantMap m_saving;                          // id -> the value a change sets, until a build has it too
    QSet<QString> m_settled, m_streamSettled;      // of those: set; set before the running stream began
    bool m_stale = false;       // the rows are the last run's: not even the journal's values are read yet
    bool m_begun = false;
    bool m_full = true;         // the next build line is followed by history, pending changes, profiles and pattern
    bool m_quiet = false;
    bool m_returned = false;    // the window came back: the next build line is followed by less than that
    bool m_ownChange = false;   // the next build differs because of our own change, which was read back
    bool m_checking = false;
    int m_revision = 0;
    QString m_scope = QStringLiteral("home"), m_streamScope, m_cacheFile;
    QProcess *m_stream = nullptr;
    QTimer m_flush;
    bool m_ready = false;
    bool m_loading = true;
    bool m_closing = false;   // the app is about to go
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
