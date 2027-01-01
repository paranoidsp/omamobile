// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marsel Nenaj
#pragma once
#include <QFileInfo>
#include <QObject>
#include <QColor>
#include <QJsonObject>
#include <QVariantList>
#include <QFileSystemWatcher>
#include <QProcess>
#include <QSet>
#include "themetokens.h"

class Backend : public QObject {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.omamobile.Settings")
    Q_PROPERTY(bool backupInstalled READ backupInstalled CONSTANT)   // the Backup page's tool is a package of its own
    Q_PROPERTY(QVariantList rows READ rows NOTIFY rowsChanged)
    Q_PROPERTY(QString page READ page NOTIFY rowsChanged)
    Q_PROPERTY(QString title READ title NOTIFY rowsChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY rowsChanged)
    Q_PROPERTY(QVariantMap themeTokens READ themeTokens NOTIFY themeChanged)
    Q_PROPERTY(QColor background READ background NOTIFY themeChanged)
    Q_PROPERTY(QColor foreground READ foreground NOTIFY themeChanged)
    Q_PROPERTY(QColor accent READ accent NOTIFY themeChanged)
    Q_PROPERTY(QColor muted READ muted NOTIFY themeChanged)
    Q_PROPERTY(int radius READ radius NOTIFY themeChanged)
    // What the window draws, as Main.qml reports it: "journal:<category>" / "journal:home" (the schema-driven
    // Settings), "about", "classic:<page>", or "loading". --page and Open() name a catalogue page; this says
    // whether that page is what's on screen (the journal covered the
    // catalogue, so --page changed only the window title).
    // the page is an app of its own: nothing is behind it
    Q_PROPERTY(bool alone READ alone CONSTANT)
    Q_PROPERTY(QString shown READ shown WRITE setShown NOTIFY shownChanged)
public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;
    QVariantList rows() const { return m_rows; }
    QString page() const { return m_page; }
    QString title() const;
    bool alone() const { return m_alone; }
    void standAlone() { m_alone = true; m_history.clear(); }   // before the QML is loaded
    bool searching() const { return !m_query.isEmpty(); }
    QVariantMap themeTokens() const { return m_themeTokens; }
    QColor background() const { return m_background; }
    QColor foreground() const { return m_foreground; }
    QColor accent() const { return m_accent; }
    QColor muted() const { return m_muted; }
    int radius() const { return m_radius; }
    Q_INVOKABLE bool navigate(const QString &page);
    QString resolvePage(const QString &page) const;   // catalog key for a name, ignoring case; empty if none
    QStringList pageNames() const { return m_catalog.keys(); }
    Q_INVOKABLE void search(const QString &query);
    Q_INVOKABLE void activate(const QString &id);
    // Back, as the shell's edge swipe sends it (Escape): out of a search,
    // then up one page, and at the top level the home screen.
    Q_INVOKABLE void back();
    // The command that shows the home screen (omamobile-shell's); the tests
    // name a stand-in, or nothing.
    void setHomeCommand(const QStringList &command) { m_homeCommand = command; }
    static bool backupInstalled() { return QFileInfo::exists("/usr/bin/omamobile-backup"); }
    // The on-screen keyboard comes up, if it runs; one that is off stays off.
    Q_INVOKABLE void showKeyboard();
    Q_INVOKABLE QString icon(const QString &name) const;
    // The people on the Credits page: GitHub logins only (no names), from the credits.json that
    // tools/gen-credits.py writes. Parsing is strict; a malformed file gives an empty list.
    Q_INVOKABLE QVariantList credits() const;
    // Version and changes: [{ title, version, changes }] of the packages that ship a changelog (changes/NAME.md, and
    // the keyboard's own file), those that are installed.
    Q_INVOKABLE QVariantList changelogs() const;
    static QVariantList parseCredits(const QByteArray &json, QString *problem = nullptr);
    Q_INVOKABLE QStringList catalogProblems() const;
    // A row with "requires": TOOL is shown only once that backend's `get` has said {"available":true} (the Battery
    // row: only on a phone whose device package declares a charge limit). The probe calls this; so do the tests.
    void setToolAvailable(const QString &tool, bool available);
    // Where the probe finds the backend scripts; tests point it at stubs so they don't depend on the host's
    // install. The probe starts from the event loop, so set this right after construction.
    void setBackendDir(const QString &dir) { m_backendDir = dir; }
    Q_SCRIPTABLE bool Open(const QString &page);
    Q_SCRIPTABLE QString Shown() const { return m_shown; }
    QString shown() const { return m_shown; }
    void setShown(const QString &shown) { if (shown != m_shown) { m_shown = shown; emit shownChanged(); } }
signals:
    void rowsChanged();
    void pageChanged();
    void themeChanged();
    void homeRequested();
    void raiseRequested();
    void shownChanged();
private:
    void rebuild();
    bool shown(const QJsonObject &row) const;
    void probe(const QString &tool);
    void reloadTheme();
    QJsonObject m_catalog;
    QVariantList m_rows;
    QString m_page = "root", m_query, m_themeFile;
    QString m_shown;
    bool m_alone = false;
    QStringList m_history;
    QStringList m_homeCommand{"omamobile-home"};
    QFileSystemWatcher m_watcher;
    QProcess m_roundingQuery;
    QProcess m_chargeProbe;
    QSet<QString> m_availableTools;
    QString m_backendDir = QStringLiteral("/usr/lib/omamobile-settings/backends");
    quint64 m_roundingGeneration = 0;
    int m_radius = 0;
    QVariantMap m_themeTokens = SettingsTheme::tokens({}, {});
    QColor m_background = m_themeTokens["background"].value<QColor>(),
           m_foreground = m_themeTokens["foreground"].value<QColor>(),
           m_accent = m_themeTokens["accent"].value<QColor>(),
           m_muted = m_themeTokens["muted"].value<QColor>();
};
