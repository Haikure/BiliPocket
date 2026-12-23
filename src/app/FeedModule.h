#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QtGlobal>

class BiliController;

class BiliFeedModule : public QObject {
  Q_OBJECT
  Q_PROPERTY(QVariantList weeklySeriesList READ weeklySeriesList NOTIFY weeklySeriesChanged)
  Q_PROPERTY(int currentWeeklyNumber READ currentWeeklyNumber NOTIFY weeklySeriesChanged)
  Q_PROPERTY(QString currentWeeklyTitle READ currentWeeklyTitle NOTIFY weeklySeriesChanged)
  Q_PROPERTY(bool weeklySeriesLoading READ weeklySeriesLoading NOTIFY weeklySeriesChanged)
public:
  explicit BiliFeedModule(BiliController *controller);
  QVariantList weeklySeriesList() const { return m_weeklySeriesList; }
  int currentWeeklyNumber() const { return m_currentWeeklyNumber; }
  QString currentWeeklyTitle() const { return m_currentWeeklyTitle; }
  bool weeklySeriesLoading() const { return m_weeklySeriesLoading; }

  Q_INVOKABLE void fetchPopular(int page = 1, int pageSize = 10);
  Q_INVOKABLE void fetchMorePopular();
  Q_INVOKABLE void fetchRanking(int rid = 0);
  Q_INVOKABLE void fetchWeeklySeriesList(bool loadLatest = true);
  Q_INVOKABLE void fetchWeeklyEpisode(int number);
  Q_INVOKABLE void fetchDynamic(const QString &type = QString(), const QString &offset = QString(), qint64 hostMid = 0);
  Q_INVOKABLE void fetchMoreDynamic();
  Q_INVOKABLE void fetchUpDynamics(qint64 hostMid, const QString &offset = QString());
  Q_INVOKABLE void fetchMoreUpDynamics();
  Q_INVOKABLE void fetchHotSearch();
  Q_INVOKABLE QObject *popularModel();
  Q_INVOKABLE QObject *rankingModel();
  Q_INVOKABLE QObject *weeklyModel();
  Q_INVOKABLE QObject *dynamicModel();
  Q_INVOKABLE QObject *upDynamicModel();
  Q_INVOKABLE QObject *hotSearchModel();

signals:
  void weeklySeriesChanged();

private:
  BiliController *m_controller;
  int m_popularPage = 1;
  int m_recommendFreshIdx = 0;
  QVariantList m_weeklySeriesList;
  int m_currentWeeklyNumber = 0;
  QString m_currentWeeklyTitle;
  bool m_weeklySeriesLoading = false;
  quint64 m_weeklyEpisodeGen = 0;
  QString m_dynamicType = QStringLiteral("all");
  QString m_dynamicOffset;
  qint64 m_dynamicHostMid = 0;
  QString m_upDynamicOffset;
  qint64 m_upDynamicHostMid = 0;
};
