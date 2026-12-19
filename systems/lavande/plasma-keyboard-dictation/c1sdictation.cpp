// SPDX-License-Identifier: LGPL-2.1-only OR LGPL-3.0-only
#include "c1sdictation.h"

C1sDictation::C1sDictation(QObject *parent)
    : QObject(parent)
{
}

void C1sDictation::setState(int state)
{
    if (m_state != state) {
        m_state = state;
        Q_EMIT stateChanged();
    }
}

void C1sDictation::toggle(const QString &locale)
{
    if (m_state == 1 && m_process) {
        // SIGTERM : le script arrête l'enregistrement et transcrit
        m_process->terminate();
        setState(2);
        return;
    }
    if (m_state != 0) {
        return;
    }

    m_process = new QProcess(this);
    m_process->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_process, &QProcess::finished, this, [this]() {
        const QString text = QString::fromUtf8(m_process->readAllStandardOutput()).trimmed();
        m_process->deleteLater();
        m_process = nullptr;
        setState(0);
        if (!text.isEmpty()) {
            Q_EMIT result(text + QLatin1Char(' '));
        }
    });
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            m_process->deleteLater();
            m_process = nullptr;
            setState(0);
        }
    });
    m_process->start(QString::fromUtf8("@dictate@") /* UTF-8 : Nix voit la dépendance */, {locale.left(2)});
    setState(1);
}
