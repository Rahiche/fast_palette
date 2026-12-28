Future<T> runOffMainThread<T>(T Function() computation) async => computation();
