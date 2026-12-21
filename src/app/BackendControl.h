#pragma once

#include <functional>

void bili_startApiServerAsync(std::function<void(bool)> onFinished);
void bili_restartApiServerAsync(std::function<void(bool)> onFinished);
void bili_stopApiServer();
