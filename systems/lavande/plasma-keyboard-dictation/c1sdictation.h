// SPDX-License-Identifier: LGPL-2.1-only OR LGPL-3.0-only
// Dictée vocale du clavier (c1s) : lance @dictate@, qui enregistre jusqu'au
// prochain appui puis transcrit hors ligne (whisper.cpp) ; le texte revient
// au clavier qui le valide dans le champ.
#pragma once

#include <QObject>
#include <QProcess>

class C1sDictation : public QObject
{
    Q_OBJECT
    // 0 : prête, 1 : enregistre, 2 : transcrit
    Q_PROPERTY(int state READ state NOTIFY stateChanged)

public:
    explicit C1sDictation(QObject *parent = nullptr);
    int state() const { return m_state; }
    Q_INVOKABLE void toggle(const QString &locale);

Q_SIGNALS:
    void stateChanged();
    void result(const QString &text);

private:
    void setState(int state);
    QProcess *m_process = nullptr;
    int m_state = 0;
};
