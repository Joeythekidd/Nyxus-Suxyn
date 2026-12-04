#pragma once
#include <QQmlApplicationEngine>
#include <QElapsedTimer>
// Measurement hooks, all OFF unless NYXUS_MEDIA_TIMING / _BENCH / _SHOTS is set.
void installDevHooks(QQmlApplicationEngine &engine, const QElapsedTimer &start);
