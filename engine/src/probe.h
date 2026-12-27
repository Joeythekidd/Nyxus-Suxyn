#pragma once
#include <QObject>
#include <QString>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class EngineProbe : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString banner READ banner CONSTANT)
public:
    explicit EngineProbe(QObject *parent = nullptr);
    QString banner() const;
    Q_INVOKABLE QVariantMap readTags(const QString &path) const;
};
